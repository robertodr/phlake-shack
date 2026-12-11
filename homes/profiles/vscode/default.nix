{
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs) vscode;
  codeWithQiskitToken = pkgs.writeShellScript "code-with-qiskit-token" ''
    QISKIT_IBM_TOKEN="$(${pkgs.coreutils}/bin/cat /run/secrets/ibm-cloud/token)" || exit 1
    export QISKIT_IBM_TOKEN
    exec ${vscode}/bin/code "$@"
  '';
in
{
  # Override the application launcher, including its New Empty Window action.
  # Keep the token out of the Nix store: the wrapper reads it only at launch.
  xdg.dataFile."applications/code.desktop".text =
    builtins.replaceStrings [ "Exec=code " ] [ "Exec=${codeWithQiskitToken} " ]
      (builtins.readFile "${vscode}/share/applications/code.desktop");

  programs.vscode = {
    enable = true;
    package = vscode;
    mutableExtensionsDir = false;
    argvSettings = {
      enable-crash-reporter = false;
      password-store = "gnome-libsecret";
    };

    profiles.default = {
      # Keep personal settings that are not declared in this profile.
      mutableUserSettings = true;
      enableUpdateCheck = false;
      enableExtensionUpdateCheck = false;
      extensions = pkgs.nix4vscode.forVscodeVersion vscode.version [
        "Gruntfuggly.todo-tree"
        "SonarSource.sonarlint-vscode"
        "aaron-bond.better-comments"
        "anthropic.claude-code"
        "asvetliakov.vscode-neovim"
        "christian-kohler.path-intellisense"
        "github.copilot"
        "github.copilot-chat"
        "github.vscode-github-actions"
        "github.vscode-pull-request-github"
        "jnoortheen.nix-ide"
        "ms-azuretools.vscode-docker"
        "ms-vscode-remote.remote-containers"
        "ms-vscode-remote.remote-ssh"
        "ms-vscode.cpptools-extension-pack"
        "ms-vsliveshare.vsliveshare"
        "myriad-dreamin.tinymist"
        "nefrob.vscode-just-syntax"
        "oderwat.indent-rainbow"
      ];

      userSettings = {
        "editor.formatOnSave" = true;
        "editor.rulers" = [
          80
          120
        ];
        "editor.lineNumbers" = "relative";
        "editor.stickyScroll.enabled" = true;
        "editor.minimap.enabled" = true;
        "editor.minimap.showSlider" = "always";
        "editor.minimap.maxColumn" = 100;
        "editor.minimap.renderCharacters" = false;
        "editor.minimap.size" = "fill";
        "editor.smoothScrolling" = true;
        "editor.guides.bracketPairs" = "active";
        "[git-commit]" = {
          "editor.rulers" = [
            50
          ];
        };
        "editor.fontFamily" = "'JuliaMono', 'Fira Code Retina', Consolas, 'Courier New', monospace";
        "extensions.experimental.affinity" = {
          "asvetliakov.vscode-neovim" = 1;
        };
        "extensions.autoCheckUpdates" = false;
        "files.trimFinalNewlines" = true;
        "files.trimTrailingWhitespace" = true;
        "files.insertFinalNewline" = true;
        "git.mergeEditor" = true;
        "telemetry.telemetryLevel" = "off";
        "update.mode" = "none";
        "workbench.sideBar.location" = "right";
        "workbench.tree.indent" = 11;
        "workbench.tree.renderIndentGuides" = "always";
        "workbench.colorCustomizations" = {
          "tree.indentGuidesStroke" = "#999999";
        };
        "workbench.tree.enableStickyScroll" = true;
        "debug.toolBarLocation" = "commandCenter";
        # NOTE needed to get past an immediate crash after startup :(
        "window.titleBarStyle" = "custom";
        "dev.containers.defaultExtensions" = [
          "Gruntfuggly.todo-tree"
          "SonarSource.sonarlint-vscode"
          "aaron-bond.better-comments"
          "anthropic.claude-code"
          "christian-kohler.path-intellisense"
          "github.copilot"
          "github.copilot-chat"
          "github.vscode-github-actions"
          "github.vscode-pull-request-github"
          "nefrob.vscode-just-syntax"
          "oderwat.indent-rainbow"
        ];
        #"cmake.pinnedCommands" = [
        #  "workbench.action.tasks.configureTaskRunner"
        #  "workbench.action.tasks.runTask"
        #];
        #"cmake.options.statusBarVisibility" = "hidden";
        #"cmake.options.advanced" = {
        #  "build" = {
        #    "statusBarVisibility" = "inherit";
        #  };
        #  "ctest" = {
        #    "statusBarVisibility" = "icon";
        #  };
        #  "launch" = {
        #    "statusBarVisibility" = "inherit";
        #  };
        #  "debug" = {
        #    "statusBarVisibility" = "inherit";
        #  };
        #};
        "chat.mcp.gallery.enabled" = true;
        "chat.mcp.discovery.enabled" = {
          "claude-desktop" = true;
          "windsurf" = false;
          "cursor-global" = false;
          "cursor-workspace" = false;
        };
        "nix.enableLanguageServer" = true;
        "nix.serverPath" = "nixd";
        "nix.serverSettings" = {
          "nixd" = {
            "formatting" = {
              "command" = [ "nixfmt" ];
            };
          };
        };
        "sonarlint.connectedMode.connections.sonarcloud" = [
          {
            "organizationKey" = "algorithmiq";
            "connectionId" = "algorithmiq";
            "region" = "EU";
          }
        ];
        "todo-tree.ripgrep.ripgrep" = lib.getExe pkgs.ripgrep;
      };
    };
  };
}
