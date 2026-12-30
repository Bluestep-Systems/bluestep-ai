# The local test bench for the macOS bootstrap: Node, the bash 3.2 that macOS ships, and small
# stand-ins for the Mac commands the scripts call. It proves the logic, not macOS itself: the real
# runs are macos-smoke.sh on GitHub's Mac runners. Nothing here reaches the network at test time.
FROM bash:3.2 AS bash32

FROM node:24-alpine
RUN apk add --no-cache curl perl perl-utils unzip zip zsh python3 ncurses-libs
COPY --from=bash32 /usr/local/bin/bash /bin/bash
COPY stubs/ /opt/mac-stubs/
RUN chmod +x /opt/mac-stubs/* \
  && ln -s /opt/mac-stubs/git-stub /usr/bin/git \
  && adduser -D -s /bin/zsh mac \
  && mkdir -p /Applications "/Library/Application Support" && chmod 777 /Applications "/Library/Application Support"
ENV PATH=/opt/mac-stubs:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
USER mac
WORKDIR /repo
