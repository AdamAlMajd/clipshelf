FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends xvfb xauth openbox dbus-x11 xclip xdotool ca-certificates \
    libgtk-3-0 libnss3 libasound2 libgbm1 libxss1 libxtst6 libnotify4 libsecret-1-0 fonts-noto-core fonts-noto-cjk fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY package.json ./
RUN npm install --no-fund --no-audit electron@$(node -p "require('./package.json').devDependencies.electron") && (node node_modules/electron/install.js || true)
