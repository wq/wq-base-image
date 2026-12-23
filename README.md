# wq base image

wq-base-image provides three Docker images for use in developing and deploying geospatial Python / Django / NodeJS / React / PostgreSQL / PostGIS applications.  It was originally created for use with the wq framework (<https://wq.io>) but can be used for any Python + Node project.

## [ghcr.io/wq/base](https://ghcr.io/wq/base)

Base container image with core dependencies, for use in production.

 * Debian 13 (Trixie)
 * Python 3.14
 * Node 24 LTS (from NodeSource)
 * GDAL 3.10
 * SpatiaLite 5.1 (mod_spatialite)
 * PostgreSQL 17 (Client Only)

## [ghcr.io/wq/ssh](https://ghcr.io/wq/ssh)

Alternative production image that extends ghcr.io/wq/base to add:
 * OpenSSH Server
 * SSH configuration for [Azure App Service](https://learn.microsoft.com/en-us/azure/app-service/configure-custom-container?tabs=debian&pivots=container-linux#enable-ssh)

## [ghcr.io/wq/dev](https://ghcr.io/wq/dev)

[Dev Container](https://containers.dev/) image that extends ghcr.io/wq/base with the following features:

 * Common utils
 * Python dev tools
 * Node dev tools
 * Git integration

[wq-docker-template](https://github.com/wq/wq-docker-template) leverages each of these images together with the standard [PostGIS image](https://hub.docker.com/r/postgis/postgis/) to provide a ready-to-use project template, fully integrated with GitHub Codespaces.

## Tags and updates

All three images are published with the same tags:

Tag | Updates
--- | ---
`v3` / `3` | Recommended. Moves to each new 3.x release, including automatic security updates.
`3.2` | Moves to each 3.2.x patch release, until 3.3 is released.
`3.2.1` | Fixed; never changes.
`latest` | The most recent release, which may be a new major version.

Patch releases are published automatically when upstream packages change (Debian security updates, Python, Node.js), with no changes to this repository.  A [scheduled workflow](.github/workflows/build.yml) checks daily and publishes the next patch version only when something has changed.  Each [release](https://github.com/wq/wq-base-image/releases) lists the software versions and the Debian packages that changed.  Minor and major releases mark changes to the images themselves, and are tagged manually.  Automatic patches are only published for the latest release, so earlier tags such as `3.1` no longer update once 3.2 is out.

Automatic releases pause (the scheduled run fails) while `main` has unreleased changes to `Dockerfile`, `Dockerfile.ssh`, `sshd_config` or `.devcontainer/`; tag a new release to resume them.  GitHub also disables scheduled workflows after 60 days without repository activity; re-enable it from the Actions tab if that happens.

> [!WARNING]
> The `main` tag is no longer updated, and does not receive security updates.  Use `v3` instead.
