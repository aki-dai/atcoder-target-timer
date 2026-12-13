import sys
import os
from urllib.parse import parse_qs, urlparse
import pandas as pd
import numpy as np
from scipy.optimize import minimize_scalar, lsq_linear
import psycopg2
from psycopg2.extras import RealDictCursor
import json
import signal

# WindowsではSIGALRMが使えないため、タイムアウト機能はUnix系でのみ動作
TIMEOUT_AVAILABLE = hasattr(signal, 'SIGALRM')

def _db_config_from_env():
    database_url = os.environ.get("DATABASE_URL")
    if database_url:
        parsed = urlparse(database_url)
        if parsed.scheme not in ("postgres", "postgresql"):
            raise RuntimeError("DATABASE_URL の形式が想定外です。postgres://user:pass@host:port/dbname を想定しています。")
        if not parsed.hostname or not parsed.path:
            raise RuntimeError("DATABASE_URL の形式が想定外です。postgres://user:pass@host:port/dbname を想定しています。")
        db = parsed.path.lstrip("/")
        sslmode = parse_qs(parsed.query).get("sslmode", [None])[0]
        return {
            "dbname": db,
            "user": parsed.username or "postgres",
            "password": parsed.password or "",
            "host": parsed.hostname,
            "port": parsed.port or 5432,
            "sslmode": sslmode,
        }

    return {
        "dbname": os.environ.get("POSTGRES_DB", "atcoder_target_timer_development"),
        "user": os.environ.get("POSTGRES_USER", "postgres"),
        "password": os.environ.get("POSTGRES_PASSWORD", "password"),
        "host": os.environ.get("POSTGRES_HOST", "127.0.0.1"),
        "port": int(os.environ.get("POSTGRES_PORT", "5432")),
        "sslmode": os.environ.get("PGSSLMODE"),
    }

def get_db_connection():
    cfg = _db_config_from_env()
    kwargs = {
        "dbname": cfg["dbname"],
        "user": cfg["user"],
        "password": cfg["password"],
        "host": cfg["host"],
        "port": cfg["port"],
    }
    if cfg.get("sslmode"):
        kwargs["sslmode"] = cfg["sslmode"]
    return psycopg2.connect(**kwargs)

def estimate_parameters_for_task(cur, contest_task_id):
    # contest_task を取得
    cur.execute(
        """
        SELECT
          ct.id,
          ct.task_screen_name,
          ct.assignment,
          ct.difficulty,
          c.contest_screen_name
        FROM contest_tasks ct
        INNER JOIN contests c
          ON c.id = ct.contest_id
        WHERE ct.id = %s
        """,
        (contest_task_id,),
    )
    task = cur.fetchone()
    if not task:
        print(f"ContestTask {contest_task_id} not found.")
        return False

    task_id = task["id"]
    task_name = task["task_screen_name"]
    contest_screen_name = task["contest_screen_name"]
    assignment = task["assignment"]
    difficulty = task["difficulty"]

    # standing_solve_time_median_bins を使って近似する
    # モデル: T(R) = A * exp(k * R) + B * R + C
    # ここで R は least_rating, T は solve_time_median(秒)
    # weight で各点に重みを持たせる（重み付き最小二乗）

    print(f"Starting fitting for contest_task_id={task_id} ({contest_screen_name} {assignment} {task_name})...")

    # 最も大きいratingのbinと、2000以上で一番小さいratingのbinを取得する
    cur.execute(
        """
        SELECT least_rating, solve_time_median, weight
        FROM standing_solve_time_median_bins
        WHERE contest_task_id = %s
          AND weight > 0
          AND solve_time_median IS NOT NULL
          AND least_rating IS NOT NULL
          AND solve_time_median <= 6000
          AND all_count IS NOT NULL
          AND all_count > 0
          AND solve_count IS NOT NULL
          AND (solve_count::float / all_count::float) >= 0.55
        ORDER BY least_rating DESC
        LIMIT 1
        """,
        (task_id,),
    )
    largest_bin = cur.fetchone()
    cur.execute(
        """
        SELECT least_rating, solve_time_median, weight
        FROM standing_solve_time_median_bins
        WHERE contest_task_id = %s
          AND weight > 0
          AND solve_time_median IS NOT NULL
          AND least_rating IS NOT NULL
          AND solve_time_median <= 6000
          AND all_count IS NOT NULL
          AND all_count > 0
          AND solve_count IS NOT NULL
          AND (solve_count::float / all_count::float) >= 0.55
          AND least_rating >= 2000
        ORDER BY least_rating ASC
        LIMIT 1
        """,
        (task_id,),
    )
    smallest_bin = cur.fetchone()
    if largest_bin is None or smallest_bin is None:
        print(f"  {task_name}: Not enough bin data. Skipping.")
        return False

    largest_solve_time_median = largest_bin["solve_time_median"]
    smallest_solve_time_median = smallest_bin["solve_time_median"]
    print(f"  {task_name}: Using bins: largest_solve_time_median={largest_solve_time_median}, smallest_solve_time_median={smallest_solve_time_median}")
    
    rating_limit_clause = ""
    if largest_solve_time_median > smallest_solve_time_median:
        rating_limit_clause = "AND least_rating <= 2000"

    cur.execute(
        """
        SELECT least_rating, solve_time_median, weight, solve_count, all_count
        FROM standing_solve_time_median_bins
        WHERE contest_task_id = %s
          AND weight > 0
          AND solve_time_median IS NOT NULL
          AND least_rating IS NOT NULL
          AND solve_time_median <= 6000
          AND all_count IS NOT NULL
          AND all_count > 0
          AND solve_count IS NOT NULL
          AND (solve_count::float / all_count::float) >= 0.55
          AND weight >= 10
        """ + rating_limit_clause,
        (task_id,),
    )
    rows = cur.fetchall()
    
    for row in rows:
        print(f"  {task_name}: least_rating={row['least_rating']}, solve_time_median={row['solve_time_median']}, weight={row['weight']}, solve_count={row['solve_count']}, all_count={row['all_count']}")

    if len(rows) < 5:
        print(f"  {task_name}: Not enough bin data (count: {len(rows)}). Skipping.")
        return False

    R_vec = np.array([float(r["least_rating"]) for r in rows], dtype=float)
    T_vec = np.array([float(r["solve_time_median"]) for r in rows], dtype=float)
    # W_vec = np.array([float(r["weight"]) for r in rows], dtype=float)
    W_vec = np.ones(len(rows), dtype=float)

    # 数値安定化: exp(k*R) の R は中心化して、A へ吸収する
    #   A*exp(k*R) = (A*exp(k*R0))*exp(k*(R-R0)) = A_shift*exp(k*r)
    # 最適化は k を1次元で探索し、固定 k に対する (A_shift,B,C) は重み付き線形最小二乗で解く。
    R0 = float(np.mean(R_vec))
    r_vec = R_vec - R0

    # bounds（ユーザーが調整した制約を踏襲）
    k_min, k_max = -0.2, -1e-6
    A_shift_bounds = (0.0, 2000000.0)
    B_bounds = (-1.0, 0.0)
    C_bounds = (0.0, 10000.0)

    w_sqrt = np.sqrt(np.maximum(W_vec, 0.0))
    y_w = w_sqrt * T_vec

    def solve_linear_given_k_inner(k):
        """内部実装: lsq_linearを実行する"""
        exp_term = np.exp(k * r_vec)
        X = np.stack([exp_term, R_vec, np.ones_like(R_vec)], axis=1)
        X_w = X * w_sqrt[:, None]

        # p = [A_shift, B, C]
        res = lsq_linear(
            X_w,
            y_w,
            bounds=(
                np.array([A_shift_bounds[0], B_bounds[0], C_bounds[0]], dtype=float),
                np.array([A_shift_bounds[1], B_bounds[1], C_bounds[1]], dtype=float),
            ),
            method="trf",
            max_iter=2000,
            lsmr_tol="auto",
            verbose=0,
        )
        if not res.success:
            return None

        A_shift, B, C = res.x
        pred = A_shift * exp_term + B * R_vec + C
        sse = float(np.sum(W_vec * (pred - T_vec) ** 2))
        return sse, float(A_shift), float(B), float(C)

    def solve_linear_given_k(k):
        """タイムアウト付きでsolve_linear_given_k_innerを呼び出す"""
        if not TIMEOUT_AVAILABLE:
            # Windows環境ではタイムアウトなしで実行
            return solve_linear_given_k_inner(k)
        
        # Unix系環境では0.1秒のタイムアウトを設定
        def timeout_handler(signum, frame):
            raise TimeoutError("solve_linear_given_k timed out after 0.1 seconds")
        
        # 既存のハンドラを保存
        old_handler = signal.signal(signal.SIGALRM, timeout_handler)
        try:
            # 0.1秒後にSIGALRMを送信（setitimerは秒単位の浮動小数点をサポート）
            try:
                signal.setitimer(signal.ITIMER_REAL, 0.1)  # 0.1秒
            except AttributeError:
                # setitimerが使えない場合（古いシステム）、alarmを使う（1秒に丸める）
                signal.alarm(1)
            
            try:
                result = solve_linear_given_k_inner(k)
                return result
            except TimeoutError:
                return None
            finally:
                # タイマーをクリア
                try:
                    signal.setitimer(signal.ITIMER_REAL, 0)
                except AttributeError:
                    signal.alarm(0)
        finally:
            # 元のハンドラを復元
            signal.signal(signal.SIGALRM, old_handler)

    # まずは粗く k を走査して、良い初期点を拾う（局所解回避）
    grid_n = 200
    k_grid = np.linspace(k_min, k_max, grid_n)
    best = None  # (sse, k, A_shift, B, C)
    for k in k_grid:
        solved = solve_linear_given_k(float(k))
        if solved is None:
            continue
        sse, A_shift, B, C = solved
        if best is None or sse < best[0]:
            best = (sse, float(k), A_shift, B, C)

    if best is None:
        print(f"  {task_name}: Fit failed (no feasible solution in k-grid).")
        return False

    print(f"  {task_name}: Best k={best[1]:.6f}, sse={best[0]:.4f}, A_shift={best[2]:.4f}, B={best[3]:.4f}, C={best[4]:.4f}")

    # k を1次元最適化で微調整（そのたびに線形最小二乗で A_shift,B,C を解く）
    def objective_k(k):
        solved = solve_linear_given_k(float(k))
        if solved is None:
            return 1e100
        return solved[0]

    refine_half_width = (k_max - k_min) / grid_n * 3.0
    k_lo = max(k_min, best[1] - refine_half_width)
    k_hi = min(k_max, best[1] + refine_half_width)
    res_k = minimize_scalar(objective_k, bounds=(k_lo, k_hi), method="bounded")
    print(f"  {task_name}: res_k={res_k.x:.6f}, success={res_k.success}")
    if res_k.success:
        solved = solve_linear_given_k(float(res_k.x))
        if solved is not None:
            sse, A_shift, B, C = solved
            best = (sse, float(res_k.x), A_shift, B, C)

    sse_est, k_est, A_shift_est, B_est, C_est = best
    # 元の A に戻す: A = A_shift * exp(-k*R0)
    A_est = float(A_shift_est * np.exp(-k_est * R0))

    print(
        f"  {task_name}: A={A_est:.4f}, k={k_est:.6f}, B={B_est:.4f}, C={C_est:.4f}, loss={sse_est:.4f}"
    )

    # target_time_parameters に保存（a=A, b=B, c=C, k=k）
    cur.execute(
        """
        INSERT INTO target_time_parameters (contest_task_id, a, b, c, k, created_at, updated_at)
        VALUES (%s, %s, %s, %s, %s, NOW(), NOW())
        ON CONFLICT (contest_task_id) DO UPDATE SET
            a = EXCLUDED.a,
            b = EXCLUDED.b,
            c = EXCLUDED.c,
            k = EXCLUDED.k,
            updated_at = NOW()
        """,
        (task_id, float(A_est), float(B_est), float(C_est), float(k_est)),
    )

    return True


def estimate_parameters(contest_screen_name):
    conn = get_db_connection()
    try:
        cur = conn.cursor(cursor_factory=RealDictCursor)

        # コンテストIDを取得
        cur.execute("SELECT id FROM contests WHERE contest_screen_name = %s", (contest_screen_name,))
        contest = cur.fetchone()
        if not contest:
            print(f"Contest {contest_screen_name} not found.")
            return

        # コンテストタスクを取得（この後、standing_solve_time_median_bins を task ごとに使う）
        cur.execute(
            """
            SELECT id, task_screen_name, assignment
            FROM contest_tasks
            WHERE contest_id = %s
            ORDER BY assignment ASC
            """,
            (contest["id"],),
        )
        tasks = cur.fetchall()

        if not tasks:
            print(f"No tasks for contest {contest_screen_name}")
            return

        ok_count = 0
        for task in tasks:
            if estimate_parameters_for_task(cur, int(task["id"])):
                ok_count += 1

        print(f"Parameter estimation completed for contest {contest_screen_name} (ok: {ok_count}/{len(tasks)})")
        conn.commit()

    except Exception as e:
        print(f"Fitting failed for contest {contest_screen_name}: {e}")
        import traceback
        traceback.print_exc()
        conn.rollback()

    finally:
        conn.close()

if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python3 estimate_params.py <contest_screen_name | contest_task_id>")
        sys.exit(1)

    arg = sys.argv[1]
    # 互換: 数字なら contest_task_id として1タスク推定、それ以外は contest_screen_name として全タスク推定
    if str(arg).isdigit():
        contest_task_id = int(arg)
        conn = get_db_connection()
        try:
            cur = conn.cursor(cursor_factory=RealDictCursor)
            ok = estimate_parameters_for_task(cur, contest_task_id)
            if ok:
                conn.commit()
                print(f"Parameter estimation completed for contest_task_id={contest_task_id}")
            else:
                conn.rollback()
        except Exception as e:
            print(f"Fitting failed for contest_task_id={contest_task_id}: {e}")
            import traceback
            traceback.print_exc()
            conn.rollback()
        finally:
            conn.close()
    else:
        estimate_parameters(arg)
