# Used by package-deb.sh only. A normal local install needs no Git or Debian tools.
find_program(DPKG_SHLIBDEPS dpkg-shlibdeps REQUIRED)
install(DIRECTORY "${GXDE_DEB_DOCS}/" DESTINATION "${CMAKE_INSTALL_DOCDIR}")

set(CPACK_GENERATOR DEB)
set(CPACK_PACKAGING_INSTALL_PREFIX /usr)
set(CPACK_STRIP_FILES ON)
set(CPACK_PACKAGE_VERSION "${PROJECT_VERSION}")
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "Local-consent desktop helper and emergency stop for GXDE Computer Use")
set(CPACK_DEBIAN_PACKAGE_MAINTAINER "GXDE Computer Use contributors <jiwangyihao@users.noreply.github.com>")
set(CPACK_DEBIAN_PACKAGE_HOMEPAGE "https://github.com/jiwangyihao/dsh-computer-use-gxde")
set(CPACK_DEBIAN_PACKAGE_SECTION utils)
set(CPACK_DEBIAN_FILE_NAME DEB-DEFAULT)
set(CPACK_DEBIAN_PACKAGE_SHLIBDEPS ON)
# Qt loads its display plugins at runtime; neither appears in DT_NEEDED.
set(CPACK_DEBIAN_PACKAGE_DEPENDS "qt6-qpa-plugins, qt6-wayland")
set(CPACK_DEBIAN_PACKAGE_RECOMMENDS "at-spi2-core")
set(CPACK_DEBIAN_PACKAGE_SUGGESTS "pipewire, xdg-desktop-portal")
include(CPack)
