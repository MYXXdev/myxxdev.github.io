// The single source of the release identity shown on every surface. tests/verify-package.py checks that the package
// version equals the Debian version in `control`, and that the visible label is the one used by the installer and Depiction.
//   MBX_DISPLAY_NAME      product name shown to people
//   MBX_RELEASE_LABEL     the visible release, fixed by product requirement: RH-15-20261217, no suffix or prefix; the Debian version below only has to sort above earlier builds
//   MBX_COMPONENT_VERSION the Debian package version. A Debian version must start with a digit, so the visible label above cannot
//                         be used here as-is (dpkg refuses it). Starting with 7 keeps it above every earlier 6.* build, so dpkg treats it as an upgrade.
#define MBX_DISPLAY_NAME "MYbloXX® One. (RootHide)"
#define MBX_RELEASE_LABEL "RH-15-20261217"
#define MBX_COMPONENT_VERSION "7-RH-15-20261217"
