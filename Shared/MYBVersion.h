// The single source of the release identity shown on every surface. tests/verify-package.py checks that the package
// version equals the Debian version in `control`, and that the visible label is the one used by the installer and Depiction.
//   MYB_DISPLAY_NAME      product name shown to people
//   MYB_RELEASE_LABEL     the visible release, fixed by product requirement: RH-15-20261201, no suffix or prefix; the Debian version below only has to sort above earlier builds
//   MYB_COMPONENT_VERSION the Debian package version. A Debian version must start with a digit, so the visible
//                         label above cannot be used here as-is (dpkg rejects it: "version number does not start
//                         with digit"). This keeps the existing digit-first scheme and starts with 6.12012026,
//                         which sorts above every earlier 6.* build, so dpkg treats this release as an upgrade.
#define MYB_DISPLAY_NAME "MYbloXX® One. (RootHide)"
#define MYB_RELEASE_LABEL "RH-15-20261201"
#define MYB_COMPONENT_VERSION "6.12012026-204-RH"
