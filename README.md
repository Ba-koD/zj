# zj

Universal Zellij session launcher for macOS/Linux and zsh/bash.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Ba-koD/zj/main/install.sh | sh
```

The installer downloads missing dependencies automatically:

- `zellij` from `zellij-org/zellij` GitHub releases
- `fzf` from `junegunn/fzf` GitHub releases

Both are installed into `~/.local/bin` by default, without sudo.

## Install Options

```sh
# Install launcher only, do not download zellij/fzf
curl -fsSL https://raw.githubusercontent.com/Ba-koD/zj/main/install.sh \
  | ZELLIJ_LAUNCHER_INSTALL_DEPS=0 sh

# Install zellij but skip fzf; launcher will use the numbered menu fallback
curl -fsSL https://raw.githubusercontent.com/Ba-koD/zj/main/install.sh \
  | ZELLIJ_LAUNCHER_INSTALL_FZF=0 sh

# Use a custom binary directory
curl -fsSL https://raw.githubusercontent.com/Ba-koD/zj/main/install.sh \
  | ZELLIJ_LAUNCHER_BIN_DIR="$HOME/bin" sh
```

## Files

- `install.sh`: one-shot installer for dependencies, launcher file, and shell rc blocks
- `README.md`: GitHub usage instructions

## Runtime

Open a new terminal. If Zellij is available, the launcher shows existing sessions plus create/quit options.

Bypass automatic launch:

```sh
NO_ZELLIJ=1 zsh
NO_ZELLIJ=1 bash
```

Helper commands:

- `zj`: open the launcher manually
- `zjl`: run `zellij list-sessions`
- `zjn <name>`: attach/create a named session
- `codexz`: run `codex` if already inside Zellij, otherwise enter/select a Zellij session first

## Remove

Remove this rc block from `~/.zshrc` and/or `~/.bashrc`:

```sh
# >>> zellij session launcher >>>
...
# <<< zellij session launcher <<<
```

Optional cleanup:

```sh
rm -rf "$HOME/.config/zellij-launcher"
rm -f "$HOME/.local/bin/zellij" "$HOME/.local/bin/fzf"
```
