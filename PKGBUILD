# Maintainer: WorkBuddy <local-build>
_pkgname=iwlwifi-force-mcc
pkgname=${_pkgname}-dkms
pkgver=7.3.9
pkgrel=1
pkgdesc='Intel iwlwifi driver with force_mcc module parameter to set firmware LAR country code for 5 GHz AP'
arch=('x86_64')
url='https://github.com/archlinux/linux'
license=('GPL-2.0-only OR BSD-3-Clause')
depends=('dkms')
conflicts=('iwlwifi-lar-disable-dkms')
source=(
  'iwlwifi-src-7.3.9-arch1.tar.zst'
  'force-mcc.patch'
  'dkms.conf'
  'iwlwifi-force-mcc.conf'
)
sha256sums=(
  '1c277c904203537c07137729866815619b6d7d302769059dcc22e56802c8dfb1'
  '4a593d8d721eafb3e56af1db6aff0daee00d0fa19e3626455e39f5e794542ac9'
  '91eeec4050d96713a6bab15746edf246c8a8317b10ff50bba23d7484f7d6ac1f'
  '3cacb13da15952184ee051f2d21a0aeddfc697129a406175abc2544a92037ee2'
)
backup=('etc/modprobe.d/iwlwifi-force-mcc.conf')
options=('!strip')

prepare() {
  patch -Np1 -i "${srcdir}/force-mcc.patch"
}

package() {
  install -Dm644 dkms.conf "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"
  sed -e "s/@PKGVER@/${pkgver}/g" -i "${pkgdir}/usr/src/${_pkgname}-${pkgver}/dkms.conf"
  cp -rT drivers/net/wireless/intel/iwlwifi "${pkgdir}/usr/src/${_pkgname}-${pkgver}/"
  install -Dm644 iwlwifi-force-mcc.conf "${pkgdir}/etc/modprobe.d/iwlwifi-force-mcc.conf"
}
