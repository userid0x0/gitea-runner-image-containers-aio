FROM docker.io/gitea/runner-images:ubuntu-26.04 AS base

ARG BUILDAH_VERSION=1.43.5 \
    CONTAINERS_AIO_VERSION=78f87b85f3d52c35afa12777e9a76f17d441f7fd \
    CRUN_VERSION=1.28 \
    FUSE_OVERLAYFS_VERSION=1.16 \
    GO_VERSION=1.27.4 \
    PODMAN_VERSION=5.8.11 \
    SKOPEO_VERSION=1.25.2

# -----------------------------------------------------------------------------

FROM base AS downloader-amd64

ADD --chown=root:root \
    --chmod=755 \
    https://github.com/containers/fuse-overlayfs/releases/download/v${FUSE_OVERLAYFS_VERSION}/fuse-overlayfs-x86_64 \
    /patch/podman/usr/bin/fuse-overlayfs

ADD --chown=root:root \
    --chmod=755 \
    https://github.com/containers/crun/releases/download/${CRUN_VERSION}/crun-${CRUN_VERSION}-linux-amd64 \
    /patch/podman/usr/bin/crun

RUN curl -L --fail https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz \
    | tar -xz -C /opt

# ---

FROM base AS downloader-arm64

ADD --chown=root:root \
    --chmod=755 \
    https://github.com/containers/fuse-overlayfs/releases/download/v${FUSE_OVERLAYFS_VERSION}/fuse-overlayfs-aarch64 \
    /patch/podman/usr/bin/fuse-overlayfs

ADD --chown=root:root \
    --chmod=755 \
    https://github.com/containers/crun/releases/download/${CRUN_VERSION}/crun-${CRUN_VERSION}-linux-arm64 \
    /patch/podman/usr/bin/crun

RUN curl -L --fail https://go.dev/dl/go${GO_VERSION}.linux-arm64.tar.gz \
    | tar -xz -C /opt

# ---

FROM downloader-${TARGETARCH} AS downloader

# -----------------------------------------------------------------------------

FROM base AS podman-builder

USER root

RUN apt update \
    && apt install -y \
      golang-go \
      go-md2man \
      libgpgme-dev \
      libseccomp-dev \
    && apt clean \
    && ( apt distclean 2>/dev/null || rm -rf /var/lib/apt/lists/* )

ADD https://github.com/containers/buildah.git#v${BUILDAH_VERSION} /src/buildah

ADD https://github.com/containers/skopeo.git#v${SKOPEO_VERSION} /src/skopeo

ADD https://github.com/containers/podman.git#v${PODMAN_VERSION} /src/podman

RUN --mount=type=bind,from=downloader,source=/opt/go,target=/opt/go \
    export PATH="/opt/go/bin:${PATH}" \
    && go version \
    && make -C /src/buildah PREFIX=/usr \
    && make -C /src/buildah install PREFIX=/patch/usr \
    && make -C /src/skopeo PREFIX=/usr \
    && make -C /src/skopeo install PREFIX=/patch/usr \
    && make -C /src/podman PREFIX=/usr \
    && make -C /src/podman install PREFIX=/patch/usr

# -----------------------------------------------------------------------------

FROM base AS runner-base

USER root

# set USER as well
# - podman performs sanity checks for subuid/subgid based on $USER
ENV RUNNER_USER=runner \
    USER=runner \
    XDG_RUNTIME_DIR=/run/user/1001

RUN groupadd -g 1001 ${RUNNER_USER} \
    && useradd -u 1001 -g ${RUNNER_USER} -G sudo -m -s /bin/bash ${RUNNER_USER} \
    && { usermod -a -G docker ${RUNNER_USER} || true; } \
    && echo "${RUNNER_USER} ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/passwordless-sudo-for-${RUNNER_USER} \
    && echo 'Defaults:ALL env_keep += "http_proxy https_proxy ftp_proxy all_proxy no_proxy"' >  /etc/sudoers.d/keep-proxy-env \
    && echo 'Defaults:ALL env_keep += "HTTP_PROXY HTTPS_PROXY FTP_PROXY ALL_PROXY NO_PROXY"' >> /etc/sudoers.d/keep-proxy-env \
    && mkdir -p  /home/${RUNNER_USER}/.ssh \
    && chmod 700 /home/${RUNNER_USER}/.ssh \
    && touch     /home/${RUNNER_USER}/.ssh/config /home/${RUNNER_USER}/.ssh/known_hosts \
    && chmod 600 /home/${RUNNER_USER}/.ssh/config /home/${RUNNER_USER}/.ssh/known_hosts \
    && mkdir -p /run/user/1001 \
    && chown -R $RUNNER_USER:$RUNNER_USER /home/${RUNNER_USER} /run/user/1001

USER ${RUNNER_USER}

# -----------------------------------------------------------------------------

FROM runner-base

USER root

RUN apt update \
    && apt install -y \
      buildah \
      containers-storage \
      crun \
      fuse-overlayfs \
      podman \
      skopeo \
    && apt clean \
    && ( apt distclean 2>/dev/null || rm -rf /var/lib/apt/lists/* )

# see https://github.com/containers/podman/discussions/20386#discussioncomment-13372671
# Allowing the files to be executed by all users
# Setting needed capacity
# Removing Setuid and Setgid bits
RUN chmod 0755 /usr/bin/newuidmap /usr/bin/newgidmap \
    && setcap cap_setuid+ep /usr/bin/newuidmap \
    && setcap cap_setgid+ep /usr/bin/newgidmap \
    && chmod -s /usr/bin/newuidmap \
    && chmod -s /usr/bin/newgidmap

RUN apt-mark hold \
      buildah \
      crun \
      fuse-overlayfs \
      podman \
      skopeo

# Copy our podman builds
COPY --from=podman-builder \
     --chown=root:root \
     /patch \
     /

# Copy downloaded crun & fuseoverlayfs
COPY --from=downloader \
     --chown=root:root \
     /patch/podman \
     /

# Copy & modify the system-wide defaults: use fuse-overlay storage.
ADD --chmod=644 \
    --chown=root:root \
    https://github.com/podman-container-tools/image_build/raw/${CONTAINERS_AIO_VERSION}/aio/containers.conf \
    /etc/containers/containers.conf
RUN mkdir -p /etc/containers/storage.rootful.conf.d \
    && echo '[storage]' > /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo 'driver = "overlay"' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo '[storage.options]' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo 'additionalimagestores = ["/usr/lib/containers/storage","/var/lib/shared"]' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo '[storage.options.overlay]' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo 'mount_program = "/usr/bin/fuse-overlayfs"' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf \
    && echo 'mountopt = "nodev,fsync=0"' >> /etc/containers/storage.rootful.conf.d/20-image_build.conf

# When RUNNER_USER is != root
# * setup subuid/subgid with identity mapping
# * pepare subfolders in user account
# * prepare XDG_RUNTIME_DIR (for redhat-actions/podman-login)
# * create a dummy .docker/config.json (for redhat-actions/podman-login)
RUN { [ "${RUNNER_USER:-root}" = "root" ] && exit 0; } \
    || echo -e "root:1:65535\n${RUNNER_USER}:1:$(( $(id -u $RUNNER_USER) - 1 ))\n${RUNNER_USER}:$(( $(id -u $RUNNER_USER) + 1 )):64535" > /etc/subuid \
    && echo -e "root:1:65535\n${RUNNER_USER}:1:$(( $(id -g $RUNNER_USER) - 1 ))\n${RUNNER_USER}:$(( $(id -u $RUNNER_USER) + 1 )):64535" > /etc/subgid \
    && mkdir -p /home/${RUNNER_USER}/.local/share/containers \
    && mkdir -p /home/${RUNNER_USER}/.config/containers \
    && mkdir -p /home/${RUNNER_USER}/.docker \
    && echo -e '{ "auths": {} }' > /home/${RUNNER_USER}/.docker/config.json \
    && chmod 600 /home/${RUNNER_USER}/.docker/config.json \
    && mkdir -p /run/user/$(id -u $RUNNER_USER) \
    && chown -R $RUNNER_USER:$RUNNER_USER /home/${RUNNER_USER} /run/user/$(id -u $RUNNER_USER)

# Create modified configurations for the unprivileged user.
ADD --chmod=644 \
    --chown=root:root \
    https://github.com/podman-container-tools/image_build/raw/${CONTAINERS_AIO_VERSION}/aio/user-containers.conf \
    /etc/containers/containers.rootless.conf.d/20-image_build.conf
RUN mkdir -p /etc/containers/storage.rootless.conf.d \
    && echo '[storage]' > /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo 'driver = "overlay"' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo '[storage.options]' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo 'additionalimagestores = ["/var/lib/shared"]' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo '[storage.options.overlay]' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo 'mount_program = "/usr/bin/fuse-overlayfs"' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf \
    && echo 'mountopt = "nodev,fsync=0"' >> /etc/containers/storage.rootless.conf.d/20-image_build.conf

# Setup the ability to use additional stores with this container image.
RUN mkdir -p /var/lib/shared/overlay-images \
             /var/lib/shared/overlay-layers \
             /var/lib/shared/vfs-images \
             /var/lib/shared/vfs-layers && \
    touch /var/lib/shared/overlay-images/images.lock && \
    touch /var/lib/shared/overlay-layers/layers.lock && \
    touch /var/lib/shared/vfs-images/images.lock && \
    touch /var/lib/shared/vfs-layers/layers.lock

# Set an environment variable to default to chroot isolation for RUN
# instructions during builds and "buildah run".
# + https://www.redhat.com/en/blog/podman-inside-container
ENV BUILDAH_ISOLATION=chroot \
    _CONTAINERS_USERNS_CONFIGURED=""

USER ${RUNNER_USER}
