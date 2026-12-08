PandaM
======

A [Pandora](https://www.pandora.com/) client for macOS 13 and later, on Apple Silicon and Intel.

PandaM is based on ApolloGene by David Seto, which is a fork of Hermes by Alex Crichton, Nicholas Riley, Winston Weinert and other contributors. Their licence is in `LICENSE`, and the upstream README is kept in `Documentation/Upstream-README.md`.

Building
--------

    make            # Debug build
    make CONFIGURATION=Release

Settings, the saved Pandora sign-in and saved stations from ApolloGene or Hermes are copied over the first time PandaM starts. The old copies are left in place.
