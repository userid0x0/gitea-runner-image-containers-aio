# Build and test using podman
```
podman build --tag localhost/gitea-runner --format docker .
podman run --rm --interactive --tty \
    --privileged --device /dev/fuse:rw --security-opt label=disable --security-opt seccomp=unconfined \
    localhost/gitea-runner
```

# Build and test using docker
```
docker build --tag localhost/gitea-runner .
docker run --rm --interactive --tty \
    --device /dev/fuse:rw --security-opt seccomp=unconfined --security-opt apparmor=unconfined
    localhost/gitea-runner
```

