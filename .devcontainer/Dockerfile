FROM mcr.microsoft.com/devcontainers/ruby:2-3.4-trixie

# Install Rails
RUN su vscode -c "gem install rails webdrivers"
RUN su vscode -c "/usr/local/rvm/bin/rvm fix-permissions"

# Default value to allow debug server to serve content over GitHub Codespace's port forwarding service
# The value is a comma-separated list of allowed domains 
ENV RAILS_DEVELOPMENT_HOSTS=".githubpreview.dev,.preview.app.github.dev,.app.github.dev"

# Install Python3 and libraries
RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get -y install --no-install-recommends \
    python3-pip \
    python3-dev \
    libpq-dev \
    && python3 -m pip install --break-system-packages \
    scipy \
    torch \
    statsmodels \
    scikit-learn \
    pandas \
    psycopg2-binary \
    && apt-get clean -y && rm -rf /var/lib/apt/lists/*

# Install Gems
# ビルドコンテキストがプロジェクトルートであることを前提としています
COPY Gemfile Gemfile.lock /tmp/
RUN cd /tmp && bundle install

# google cloud sdk
RUN /workspaces/google-cloud-sdk/install.sh --quiet
RUN /workspaces/google-cloud-sdk/bin/gcloud auth login
RUN /workspaces/google-cloud-sdk/bin/gcloud config set project atcoder-target-timer

# [Optional] Uncomment this section to install additional OS packages.
# RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
#     && apt-get -y install --no-install-recommends <your-package-list-here>

# [Optional] Uncomment this line to install additional gems.
# RUN su vscode -c "gem install <your-gem-names-here>"

# [Optional] Uncomment this line to install global node packages.
# RUN su vscode -c "source /usr/local/share/nvm/nvm.sh && npm install -g <your-package-here>" 2>&1
