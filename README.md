# Docker-related Files and Info

[![Quality](https://img.shields.io/badge/quality-production-green)](https://curity.io/resources/code-examples/status/)
[![Availability](https://img.shields.io/badge/availability-binary-blue)](https://curity.io/resources/code-examples/status/)

This repository contains Dockerfiles and other resources that can be used to create Docker images of the [Curity Identity Server](https://curity.io). 

# How it works

[versions.yaml](versions.yaml) is the single place that describes what is built:

* `images` lists the Dockerfile, base image and tags of each distribution.
* `versions` lists the releases that every image is built for, with any hotfixes to apply.

The Dockerfiles are shared by all versions and take the version as the build argument `VERSION`.

The scripts need `docker` (with buildx), `jq` and [`yq` v4](https://github.com/mikefarah/yq).

# Adding a new version

Run `VERSION=X.X.X ./add-release.sh`, or edit the `versions` list in `versions.yaml` by hand.

Only the latest patch of each minor version is kept, so adding `11.7.1` replaces `11.7.0`.

# Image updates 

Since the base OS of the images can regularly be patched, the script `update-multiplatform-images.sh` is run every day to make sure that the images contain the latest security fixes. 

The script compares the layers of each published image with its latest base OS image, using only metadata from the registries. If the base image has changed, it downloads the release from Curity's release API, rebuilds the image and pushes it to Curity's Azure Container Registry. Images that are already based on the latest base image are skipped.

To rebuild images even if their base image has not changed, set `FORCE_UPDATE_VERSION` (a list of versions) or `FORCE_DISTRO` (e.g. `debian`).
  
So, the tag of the form `<version>-<os>` always contains the latest built image.

Also, the tag `<minor>-<os>`, i.e `9.0-ubuntu` is updated with a new patch version if that exists. So if `9.0.1` is released, the `9.0-<os>` tags will point to `9.0.1-<os>` tag and after that point only the latest patch for each minor version will be daily updated.

# Building a single image

* Download the linux release from the [Curity Developer portal](https://developer.curity.io/downloads)
* Extract the release in the root of this project, in a directory named `idsvr-<VERSION>-<ARCH>`, where `<ARCH>` is `amd64` or `arm64` (for `rhel`, use `idsvr-<VERSION>`)
* Run the command `docker build --build-arg VERSION=<VERSION> -t <image_tag> -f Dockerfile-<DISTRO> .`

The `centos` and `rhel` Dockerfiles are not built by the scripts, but can be used this way.

# Customizing the image

The Curity Identity Server is a Java based product and can run in many docker setups.\
The default docker image runs as a low privilege `10001` user account (`idsvr`).\
Customers can update this user account and apply their own image policy when required.

## Kubernetes Non Root Check

You may need to deploy the docker image and also use the Kubernetes `runAsNonRoot` security context setting:

```yaml
spec:
  securityContext:
    runAsNonRoot: true
  containers:
  - name: curity
    image: custom_idsvr:latest
```

If so, you will need to configure a numeric user ID.\
Do so by removing the default user and adding a numeric user and group.\
Then change file ownership to that user, which will inherit existing permissions.

```dockerfile
FROM curity.azurecr.io/curity/idsvr:latest
USER root

RUN deluser idsvr && \
    groupadd --system --gid 10000 idsvr && \
    useradd  --system --gid idsvr --uid 10001 --shell /bin/bash --create-home idsvr && \
    chown -R 10001 /opt/idsvr
USER 10001
```

> [!IMPORTANT]
> Images after version 9.0.0 already use the user `10001` instead of `idsvr` which means the `runAsNonRoot: true` securityContext is allowed by default  

## Custom image based on the provided images

If you need to install extra tools, you can do so by overlaying our image. 
In some cases, operation can only run with the root user. In that case it is advisable to switch to the root user, perform the operation that requires more permissions and then switch back to the user of the image

```dockerfile
USER root 
...
RUN apt-get install -y curl
...
USER 10001:1000

```
Also copying resources in the server files, i.e plugins can be done like so:
```dockerfile
COPY --chown=10001:10000 custom-plugin.jar /opt/idsvr/usr/share/plugins/custom-plugin-group/
```

> [!NOTE]
> For images before version 9.0.0 use `USER idsvr:idsvr`


# Contributing

Pull requests are welcome. To do so, just fork this repo, and submit a pull request. 

# License

The software running in the Docker containers produced by the Dockerfiles maintained in this repository is licensed by Curity AB and others. The Docker-related files and resources maintained in this respository are licensed under the [Apache 2 license](LICENSE).

# More Information

Please visit [curity.io](https://curity.io/) for more information about the Curity Identity Server.

Copyright (C) 2019 Curity AB.
