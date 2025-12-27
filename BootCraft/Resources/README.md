# BootCraft Resources

This directory contains resources bundled with the BootCraft application.

## GRUB Directory

The `GRUB/` folder should contain pre-compiled GRUB2 bootloader files:

### For BIOS booting (Legacy)

- `i386-pc/` - GRUB modules for BIOS systems
  - `boot.img`
  - `core.img`
  - Various `.mod` files

### For UEFI booting

- `x86_64-efi/` - GRUB modules for UEFI systems
  - `grubx64.efi` - The main EFI bootloader
  - Various `.mod` files

### Common files

- `fonts/unicode.pf2` - Font file for GRUB menu
- `grub.cfg.template` - Template for generating boot configuration

## Obtaining GRUB Files

You can obtain GRUB files in several ways:

### Option 1: Install via Homebrew

```bash
brew install x86_64-elf-grub
```

### Option 2: Download pre-built binaries

Download from the official GRUB website or a trusted source.

### Option 3: Build from source

```bash
git clone https://git.savannah.gnu.org/git/grub.git
cd grub
./configure
make
```

## Note

For the initial development version, the app will create a minimal GRUB setup.
Full GRUB bootloader files should be added for production use.
