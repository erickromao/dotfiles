# dotfiles

Arch Linux + Hyprland (Lua config) + quickshell + sddm. Managed with GNU stow:
each top-level directory mirrors `$HOME`.

## Fresh install (archinstall: GRUB, ext4, zram, Hyprland, sddm, pipewire, NetworkManager)

```sh
sudo pacman -S --needed git base-devel stow
git clone https://github.com/erickromao/dotfiles ~/dotfiles
cd ~/dotfiles

# packages
sudo pacman -S --needed - < packages/pacman.txt
git clone https://aur.archlinux.org/yay.git /tmp/yay && (cd /tmp/yay && makepkg -si)
yay -S --needed - < packages/aur.txt

# configs (back up any existing ~/.config/<dir> first)
stow fish hypr kitty nvim quickshell swaync swayosd tmux gtk
```

Not tracked on purpose: `fish_variables` (can hold secrets), wallpapers in
`~/.config/backgrounds`, browser profiles, keyrings.
