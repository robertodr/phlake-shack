{
  programs.fzf = {
    enable = true;
    # Atuin owns Ctrl-R; keep fzf's other shell bindings.
    historyWidget.command = "";
  };
}
