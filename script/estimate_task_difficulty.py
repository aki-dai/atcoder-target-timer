#!/usr/bin/env python3
"""
contest_tasks.difficulty を AtCoder のdifficulty JSONではなく、DBに保存された
「各参加者のレーティング」と「各タスクを正解したか(accepted>0)」から推定する。

推定方法:
- タスクごとに (rating, solved) を集める
- 項目反応理論(IRT)に基づき推定する
  - Rasch(1PL): P(solved=1 | rating) = sigmoid((rating - difficulty) / scale)
    - 難易度difficultyは「期待正解数 = 観測正解数」を満たすように推定する
    - ここで P=0.5 となる rating が difficulty（AtCoder difficulty相当）になる
  - 2PL: P = sigmoid(a * (rating - difficulty) / scale)（aも同時推定）

注意:
- Railsの config/database.yml はERBを含むため、Ruby(ERB+YAML)で評価して読み取る
- 依存パッケージは最小にしている(主に numpy, psycopg2-binary)。plotは任意。
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from urllib.parse import parse_qs, urlparse
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np

try:
    import psycopg2
    import psycopg2.extras
except Exception as e:  # pragma: no cover
    psycopg2 = None
    _PSYCOPG_ERR = e


@dataclass(frozen=True)
class DbConfig:
    host: str
    port: int
    database: str
    user: str
    password: str
    sslmode: Optional[str]


def _ruby_eval_database_yml(database_yml_path: Path, env_name: str) -> Dict[str, object]:
    """
    Rubyで ERB + YAML を評価し、指定envのHashをJSONで返す。
    """
    ruby = os.environ.get("RUBY", "ruby")
    cmd = [
        ruby,
        "-rerb",
        "-ryaml",
        "-rjson",
        "-e",
        (
            "path=ARGV[0]; env=ARGV[1];"
            "y=YAML.load(ERB.new(File.read(path)).result);"
            "cfg=y.fetch(env);"
            "puts JSON.generate(cfg)"
        ),
        str(database_yml_path),
        env_name,
    ]
    try:
        out = subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
    except subprocess.CalledProcessError as e:
        raise RuntimeError(
            "database.yml の評価に失敗しました。"
            "Rubyが使えること、ファイルパス/環境名が正しいことを確認してください。\n"
            f"cmd: {cmd}\n"
            f"output:\n{e.output}"
        ) from e
    return json.loads(out)


def load_db_config(database_yml_path: Path, env_name: str) -> DbConfig:
    """
    Railsの database.yml を評価して接続情報を取り出す。
    DATABASE_URL が設定されている場合はそれを優先する。
    """
    database_url = os.environ.get("DATABASE_URL")
    if database_url:
        parsed = urlparse(database_url)
        if parsed.scheme not in ("postgres", "postgresql"):
            raise RuntimeError("DATABASE_URL の形式が想定外です。postgres://user:pass@host:port/dbname を想定しています。")
        if not parsed.hostname or not parsed.path:
            raise RuntimeError("DATABASE_URL の形式が想定外です。postgres://user:pass@host:port/dbname を想定しています。")
        db = parsed.path.lstrip("/")
        sslmode = parse_qs(parsed.query).get("sslmode", [None])[0]
        return DbConfig(
            host=parsed.hostname,
            port=int(parsed.port or 5432),
            database=db,
            user=parsed.username or "postgres",
            password=parsed.password or "",
            sslmode=sslmode,
        )

    cfg = _ruby_eval_database_yml(database_yml_path, env_name)
    host = str(cfg.get("host") or "127.0.0.1")
    port = int(cfg.get("port") or 5432)
    database = str(cfg.get("database"))
    user = str(cfg.get("username") or cfg.get("user") or "postgres")
    password = str(cfg.get("password") or "")
    if not database:
        raise RuntimeError("database.yml から database 名を取得できませんでした。")
    return DbConfig(host=host, port=port, database=database, user=user, password=password, sslmode=None)


def connect_db(cfg: DbConfig):
    if psycopg2 is None:  # pragma: no cover
        raise RuntimeError(
            "psycopg2 が import できませんでした。"
            " `pip install psycopg2-binary` を試してください。\n"
            f"import error: {_PSYCOPG_ERR}"
        )
    kwargs = {
        "host": cfg.host,
        "port": cfg.port,
        "dbname": cfg.database,
        "user": cfg.user,
        "password": cfg.password,
    }
    if cfg.sslmode:
        kwargs["sslmode"] = cfg.sslmode
    return psycopg2.connect(**kwargs)


def fetch_task_samples(
    conn,
    contest_screen_name: Optional[str],
    min_competition_count: int,
    rated_only: bool,
) -> Dict[int, Dict[str, object]]:
    """
    タスクごとに (rating, solved) サンプルを取得する。
    戻り値:
      {contest_task_id: {"task_screen_name": str, "assignment": str|None, "samples": List[(rating:int, solved:int)]}}
    """
    where: List[str] = [
        "s.user_deleted IS NOT TRUE",
        "s.rating_at_that_time IS NOT NULL",
        "s.competition_count IS NOT NULL",
        "s.competition_count >= %s",
    ]
    params: List[object] = [min_competition_count]

    if rated_only:
        where.append("s.rated = TRUE")

    if contest_screen_name:
        where.append("c.contest_screen_name = %s")
        params.append(contest_screen_name)

    sql = f"""
        SELECT
          ct.id AS contest_task_id,
          ct.task_screen_name AS task_screen_name,
          ct.assignment AS assignment,
          s.rating_at_that_time AS rating,
          CASE WHEN COALESCE(tr.accepted, 0) > 0 THEN 1 ELSE 0 END AS solved
        FROM contest_tasks ct
        INNER JOIN contests c ON c.id = ct.contest_id
        INNER JOIN task_results tr ON tr.contest_task_id = ct.id
        INNER JOIN standings s ON s.id = tr.standing_id
        WHERE {" AND ".join(where)}
        ORDER BY ct.id, rating
    """

    by_task: Dict[int, Dict[str, object]] = {}
    with conn.cursor(cursor_factory=psycopg2.extras.DictCursor) as cur:
        cur.execute(sql, params)
        for row in cur.fetchall():
            tid = int(row["contest_task_id"])
            if tid not in by_task:
                by_task[tid] = {
                    "task_screen_name": str(row["task_screen_name"]),
                    "assignment": row["assignment"],
                    "samples": [],
                }
            by_task[tid]["samples"].append((int(row["rating"]), int(row["solved"])))
    return by_task


@dataclass
class LogisticFitResult:
    ok: bool
    difficulty: Optional[float]
    b0: Optional[float]
    b1: Optional[float]
    n: int
    solved: int
    unsolved: int
    reason: Optional[str] = None


def _sigmoid(z: np.ndarray) -> np.ndarray:
    z = np.clip(z, -60.0, 60.0)
    return 1.0 / (1.0 + np.exp(-z))

def _sigmoid_scalar(z: float) -> float:
    if z > 60.0:
        return 1.0
    if z < -60.0:
        return 0.0
    return 1.0 / (1.0 + math.exp(-z))


def fit_logistic_1d_newton(
    x: np.ndarray,
    y: np.ndarray,
    l2: float = 1e-4,
    max_iter: int = 50,
    tol: float = 1e-7,
) -> Tuple[float, float]:
    """
    1次元(+切片)のロジスティック回帰を、L2正則化付きでNewton法で解く。
    返り値: (b0, b1) ただし入力xは標準化済み(平均0, 分散1)を想定。
    """
    b = np.zeros(2, dtype=np.float64)
    for _ in range(max_iter):
        z = b[0] + b[1] * x
        p = _sigmoid(z)
        w = p * (1.0 - p)

        g0 = float(np.sum(y - p) - l2 * b[0])
        g1 = float(np.sum((y - p) * x) - l2 * b[1])
        g = np.array([g0, g1], dtype=np.float64)

        h00 = -float(np.sum(w) + l2)
        h01 = -float(np.sum(w * x))
        h11 = -float(np.sum(w * x * x) + l2)
        H = np.array([[h00, h01], [h01, h11]], dtype=np.float64)

        try:
            step = np.linalg.solve(H, g)
        except np.linalg.LinAlgError:
            break

        b_new = b - step
        if float(np.linalg.norm(b_new - b)) < tol:
            b = b_new
            break
        b = b_new
    return float(b[0]), float(b[1])

def estimate_difficulty_rasch_bisection(
    samples: Sequence[Tuple[float, int]],
    min_samples: int,
    min_solved: int,
    min_unsolved: int,
    scale: float,
    max_iter: int = 80,
) -> LogisticFitResult:
    """
    Rasch(1PL)モデルで difficulty を推定する。
      P_i(d) = sigmoid((rating_i - d) / scale)
    difficulty d は、sum_i P_i(d) = solved_count を満たすように求める。

    返す b0/b1 は、P = sigmoid(b0 + b1*rating) 表現に合わせたもの:
      b1 = 1/scale, b0 = -d/scale
    """
    n = len(samples)
    if n < min_samples:
        return LogisticFitResult(ok=False, difficulty=None, b0=None, b1=None, n=n, solved=0, unsolved=0, reason="サンプル数不足")

    ratings = np.array([r for r, _ in samples], dtype=np.float64)
    y = np.array([s for _, s in samples], dtype=np.float64)
    solved = int(np.sum(y))
    unsolved = int(n - solved)

    if solved < min_solved or unsolved < min_unsolved:
        return LogisticFitResult(
            ok=False,
            difficulty=None,
            b0=None,
            b1=None,
            n=n,
            solved=solved,
            unsolved=unsolved,
            reason="正解/不正解の偏りが大きい",
        )

    if scale <= 0:
        return LogisticFitResult(ok=False, difficulty=None, b0=None, b1=None, n=n, solved=solved, unsolved=unsolved, reason="scaleが不正")

    min_r = float(np.min(ratings))
    max_r = float(np.max(ratings))

    # 十分広い探索区間を取る
    lo = min_r - 10.0 * scale
    hi = max_r + 10.0 * scale

    def expected_solved(d: float) -> float:
        z = (ratings - d) / scale
        p = _sigmoid(z)
        return float(np.sum(p))

    # f(d)=E[solved]-observed は d に対して単調減少
    target = float(solved)
    flo = expected_solved(lo) - target
    fhi = expected_solved(hi) - target

    # 念のため、符号が逆転していない場合は区間を広げる
    # ただし極端な場合(ほぼ全員正解/不正解)は先に弾いている
    expand = 0
    while flo < 0.0 and expand < 5:
        lo -= 10.0 * scale
        flo = expected_solved(lo) - target
        expand += 1
    expand = 0
    while fhi > 0.0 and expand < 5:
        hi += 10.0 * scale
        fhi = expected_solved(hi) - target
        expand += 1

    if flo < 0.0 or fhi > 0.0:
        return LogisticFitResult(
            ok=False,
            difficulty=None,
            b0=None,
            b1=None,
            n=n,
            solved=solved,
            unsolved=unsolved,
            reason="探索区間の構築に失敗",
        )

    for _ in range(max_iter):
        mid = (lo + hi) / 2.0
        fmid = expected_solved(mid) - target
        if abs(fmid) < 1e-6:
            lo = hi = mid
            break
        if fmid > 0.0:
            lo = mid
        else:
            hi = mid

    d = (lo + hi) / 2.0
    b1 = 1.0 / float(scale)
    b0 = -d / float(scale)
    return LogisticFitResult(ok=True, difficulty=float(d), b0=float(b0), b1=float(b1), n=n, solved=solved, unsolved=unsolved)


def estimate_difficulty_from_samples(
    samples: Sequence[Tuple[float, int]],
    min_samples: int,
    min_solved: int,
    min_unsolved: int,
    l2: float,
) -> LogisticFitResult:
    # 2PL相当(識別力も推定)として、従来の「標準化 + Newton」を残す
    # 注意: scale を入れたい場合は、rating を (rating/scale) に変換してから入れるのが自然
    n = len(samples)
    if n < min_samples:
        return LogisticFitResult(ok=False, difficulty=None, b0=None, b1=None, n=n, solved=0, unsolved=0, reason="サンプル数不足")

    ratings = np.array([r for r, _ in samples], dtype=np.float64)
    y = np.array([s for _, s in samples], dtype=np.float64)
    solved = int(np.sum(y))
    unsolved = int(n - solved)

    if solved < min_solved or unsolved < min_unsolved:
        return LogisticFitResult(
            ok=False,
            difficulty=None,
            b0=None,
            b1=None,
            n=n,
            solved=solved,
            unsolved=unsolved,
            reason="正解/不正解の偏りが大きい",
        )

    mu = float(np.mean(ratings))
    sigma = float(np.std(ratings))
    if sigma <= 1e-9:
        return LogisticFitResult(ok=False, difficulty=None, b0=None, b1=None, n=n, solved=solved, unsolved=unsolved, reason="ratingの分散が小さい")

    x = (ratings - mu) / sigma
    b0_s, b1_s = fit_logistic_1d_newton(x=x, y=y, l2=l2)

    if abs(b1_s) < 1e-9:
        return LogisticFitResult(ok=False, difficulty=None, b0=None, b1=None, n=n, solved=solved, unsolved=unsolved, reason="回帰係数が小さすぎる")

    x_star = -b0_s / b1_s
    difficulty = mu + sigma * x_star

    b1 = b1_s / sigma
    b0 = b0_s - (b1_s * mu / sigma)
    return LogisticFitResult(ok=True, difficulty=float(difficulty), b0=float(b0), b1=float(b1), n=n, solved=solved, unsolved=unsolved)


def maybe_plot(
    out_png: Path,
    samples: Sequence[Tuple[float, int]],
    b0: float,
    b1: float,
    title: str,
):
    """
    matplotlib が入っていれば散布図と回帰曲線を保存する。無ければ何もしない。
    """
    try:
        import matplotlib.pyplot as plt
    except Exception:
        return

    ratings = np.array([r for r, _ in samples], dtype=np.float64)
    y = np.array([s for _, s in samples], dtype=np.float64)

    xs = np.linspace(np.min(ratings), np.max(ratings), 200)
    ps = 1.0 / (1.0 + np.exp(-(b0 + b1 * xs)))

    rng = np.random.default_rng(0)
    yj = y + rng.normal(0.0, 0.02, size=y.shape)

    plt.figure(figsize=(8, 4))
    plt.scatter(ratings, yj, s=6, alpha=0.25, label="solved(0/1)")
    plt.plot(xs, ps, color="red", linewidth=2, label="logistic fit")
    plt.ylim(-0.1, 1.1)
    plt.xlabel("rating_at_that_time")
    plt.ylabel("P(solved)")
    plt.title(title)
    plt.grid(True, alpha=0.3)
    plt.legend()
    out_png.parent.mkdir(parents=True, exist_ok=True)
    plt.tight_layout()
    plt.savefig(out_png)
    plt.close()


def update_task_difficulty(conn, contest_task_id: int, difficulty_int: int) -> None:
    with conn.cursor() as cur:
        cur.execute(
            "UPDATE contest_tasks SET difficulty=%s, updated_at=NOW() WHERE id=%s",
            (difficulty_int, contest_task_id),
        )


def main(argv: Optional[Sequence[str]] = None) -> int:
    p = argparse.ArgumentParser(description="DBから contest_tasks.difficulty を推定する")
    p.add_argument("--env", default=os.environ.get("RAILS_ENV", "development"), help="Rails環境名 (default: development)")
    p.add_argument(
        "--database-yml",
        default=str(Path(__file__).resolve().parents[1] / "config" / "database.yml"),
        help="config/database.yml のパス",
    )
    p.add_argument("--contest", default=None, help="contest_screen_name (例: abc424)。指定しない場合は全contest")
    p.add_argument("--min-competition-count", type=int, default=1, help="s.competition_count の下限")
    p.add_argument("--include-unrated", action="store_true", help="rated=false も含める(デフォルトは除外)")

    p.add_argument("--min-samples", type=int, default=200, help="タスクごとの最小サンプル数")
    p.add_argument("--min-solved", type=int, default=20, help="タスクごとの最小 solved 数")
    p.add_argument("--min-unsolved", type=int, default=20, help="タスクごとの最小 unsolved 数")
    p.add_argument("--l2", type=float, default=1e-4, help="ロジスティック回帰のL2正則化")
    p.add_argument("--model", choices=["rasch", "2pl"], default="rasch", help="推定モデル (default: rasch)")
    p.add_argument("--scale", type=float, default=400.0, help="Rasch/2PLのスケール(AtCoder ratingの温度係数) (default: 400)")

    p.add_argument("--plot-dir", default=None, help="指定するとタスクごとにPNGを保存 (例: tmp/difficulty_plots)")
    p.add_argument("--update-db", action="store_true", help="推定したdifficultyをDBへ書き込む")
    p.add_argument("--dry-run", action="store_true", help="DB更新をしない(ログだけ)。--update-db と併用しない")
    args = p.parse_args(argv)

    if args.update_db and args.dry_run:
        print("エラー: --update-db と --dry-run は同時に指定できません。", file=sys.stderr)
        return 2

    cfg = load_db_config(Path(args.database_yml), args.env)
    rated_only = not args.include_unrated

    conn = connect_db(cfg)
    conn.autocommit = False
    try:
        by_task = fetch_task_samples(
            conn=conn,
            contest_screen_name=args.contest,
            min_competition_count=args.min_competition_count,
            rated_only=rated_only,
        )
        if not by_task:
            print("対象データがありません。条件(コンテスト名など)を確認してください。")
            return 0

        plot_dir = Path(args.plot_dir) if args.plot_dir else None

        ok_count = 0
        ng_count = 0
        for tid, info in by_task.items():
            samples = info["samples"]
            task_screen_name = info["task_screen_name"]
            assignment = info.get("assignment")
            label = f"{assignment or ''}{task_screen_name}".strip()

            if args.model == "rasch":
                res = estimate_difficulty_rasch_bisection(
                    samples=samples,
                    min_samples=args.min_samples,
                    min_solved=args.min_solved,
                    min_unsolved=args.min_unsolved,
                    scale=args.scale,
                )
            else:
                # 2PLはratingを scale で割って推定し、difficultyはrating単位に戻す
                scaled_samples = [(float(r) / float(args.scale), s) for r, s in samples]
                res_scaled = estimate_difficulty_from_samples(
                    samples=scaled_samples,
                    min_samples=args.min_samples,
                    min_solved=args.min_solved,
                    min_unsolved=args.min_unsolved,
                    l2=args.l2,
                )
                if res_scaled.ok and res_scaled.difficulty is not None:
                    res = LogisticFitResult(
                        ok=True,
                        difficulty=float(res_scaled.difficulty * args.scale),
                        b0=float(res_scaled.b0),
                        b1=float(res_scaled.b1) / float(args.scale),
                        n=res_scaled.n,
                        solved=res_scaled.solved,
                        unsolved=res_scaled.unsolved,
                        reason=None,
                    )
                else:
                    res = res_scaled

            if not res.ok:
                ng_count += 1
                print(f"[SKIP] contest_task_id={tid} {label} n={res.n} solved={res.solved} unsolved={res.unsolved} reason={res.reason}")
                continue

            ok_count += 1
            difficulty_int = int(round(res.difficulty))
            print(
                f"[OK] contest_task_id={tid} {label} "
                f"n={res.n} solved={res.solved} unsolved={res.unsolved} "
                f"difficulty≈{res.difficulty:.1f} (round={difficulty_int})"
            )

            if plot_dir is not None and res.b0 is not None and res.b1 is not None:
                safe_name = re.sub(r"[^a-zA-Z0-9._-]+", "_", label) or f"task_{tid}"
                out_png = plot_dir / f"{tid}_{safe_name}.png"
                maybe_plot(
                    out_png=out_png,
                    samples=samples,
                    b0=float(res.b0),
                    b1=float(res.b1),
                    title=f"{label} (id={tid}) difficulty~{res.difficulty:.1f}",
                )

            if args.update_db:
                update_task_difficulty(conn, contest_task_id=tid, difficulty_int=difficulty_int)

        if args.update_db:
            conn.commit()
        else:
            conn.rollback()

        print(f"完了: ok={ok_count} skip={ng_count} (update_db={args.update_db})")
        return 0
    finally:
        conn.close()


if __name__ == "__main__":
    raise SystemExit(main())


