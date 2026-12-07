[![Docker Image](https://img.shields.io/badge/Docker%20Image-available-success&style=flat)](https://hub.docker.com/r/userid0x0/gitea-runner-image-containers-aio)
[![Build](https://img.shields.io/github/actions/workflow/status/userid0x0/gitea-runner-image-containers-aio/oci-image.yml?branch=master&label=build&logo=github&style=flat)](https://github.com/userid0x0/gitea-runner-image-containers-aio/actions)
[![Github Repo](https://img.shields.io/badge/github-repo-blue?logo=github&style=flat)](https://github.com/userid0x0/gitea-runner-image-containers-aio)


# gitea-runner-image-containers-aio

A Image overlay for Gitea Runner Images (gitea/runner-images:ubuntu-26.04) adding Podman/Buildah/Skopeo as in https://github.com/podman-container-tools/image_build.

Podman is compiled manually for the latest 5.8.x version. Skopeo and Buildah versions are aligned to Podman.

I used `78f87b85f3d52c35afa12777e9a76f17d441f7fd` from https://github.com/podman-container-tools/image_build for the podman configuration.

# Deployments
* `docker.io/userid0x0/gitea-runner-image-containers-aio:runner-26.04`

# Usage with gitea-runner
Set the following configuration for `gitea-runner` `config.yaml`.

The image is tested with the _dind_ variant of gitea-runner - compare also https://github.com/userid0x0/act_runner-docuum-dind.

```yaml
...
runner:
  labels:
    - "ubuntu-latest:docker://docker.io/userid0x0/gitea-runner-image-containers-aio:runner-26.04"
...
container:
  options: >
    --device /dev/fuse --security-opt seccomp=unconfined --security-opt apparmor=unconfined
    --group-add <gid of group 'docker' in DinD image e.g. 1001 for userid0x0/act_runner-docuum-dind>
    # <other options>
...
```

# Build and test using podman
```bash
podman build --tag localhost/gitea-runner --format docker .
podman run --rm --interactive --tty \
    --privileged --device /dev/fuse:rw --security-opt label=disable --security-opt seccomp=unconfined \
    localhost/gitea-runner
```

# Build and test using docker
```bash
docker build --tag localhost/gitea-runner .
docker run --rm --interactive --tty \
    --device /dev/fuse:rw --security-opt seccomp=unconfined --security-opt apparmor=unconfined
    localhost/gitea-runner
```
