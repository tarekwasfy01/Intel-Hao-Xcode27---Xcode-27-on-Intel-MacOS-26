cask "intel-hao-xcode27" do
  version :latest
  sha256 :no_check

  url "https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/latest/download/Intel-Hao-Xcode27-Installer-latest-DeveloperID.pkg"
  name "Intel-Hao-Xcode27 Installer"
  desc "Install and prepare Xcode 27 on Intel Macs with the Hao runtime"
  homepage "https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26"

  depends_on arch: :intel

  pkg "Intel-Hao-Xcode27-Installer-latest-DeveloperID.pkg"

  uninstall pkgutil: "com.intelhaoxcode.installer.pkg",
            delete: "/Applications/Intel-Hao-Xcode27 Installer.app"
end
