{
  pkgs,
  dancer,
  kellanved,
}:
let
  inherit (pkgs) lib;
  inherit (dancer.config) networking users;
  home = dancer.config.home-manager.users.roberto;
  server = home.programs.t3code;
  unit = home.systemd.user.services.t3code;
  bin = lib.getExe' server.package "t3";
  profileBin = "${home.home.profileDirectory}/bin";
  port = 3773;
  opensPort =
    firewall:
    lib.elem port firewall.allowedTCPPorts
    || lib.any (range: range.from <= port && port <= range.to) firewall.allowedTCPPortRanges;
  settings = (pkgs.formats.json { }).generate "t3code-test-settings.json" (
    server.userSettings // { defaultTheme = "dark"; }
  );
  browser = pkgs.writeText "t3code-test-browser.py" ''
    from pathlib import Path
    from urllib.error import HTTPError
    from urllib.request import Request, urlopen
    import json, os, sys

    os.umask(0o077)
    base = "http://127.0.0.1:13773"
    cookie_path = Path("/run/t3-test/cookie")

    def request(route, data=None, cookie=None):
        headers = {"Content-Type": "application/json"}
        if cookie is not None:
            headers["Cookie"] = cookie
        body = None if data is None else json.dumps(data).encode()
        with urlopen(Request(base + route, body, headers), timeout=5) as response:
            return json.load(response), response.headers

    if sys.argv[1] == "pair":
        assert request("/api/auth/session")[0]["authenticated"] is False
        pairing = json.loads(Path("/run/t3-test/pairing.json").read_text())
        assert pairing["pairUrl"].startswith(base + "/pair#")
        data = {"credential": pairing["credential"]}
        body, headers = request("/api/auth/browser-session", data)
        assert body["authenticated"] is True
        cookie_path.write_text(headers["Set-Cookie"].split(";", 1)[0])
        try:
            request("/api/auth/browser-session", data)
        except HTTPError as e:
            assert 400 <= e.code < 500
        else:
            raise AssertionError("A consumed pairing credential was reusable")
    assert request("/api/auth/session", cookie=cookie_path.read_text())[0]["authenticated"] is True
  '';
in
assert server.enable && server.server.enable;
assert users.users.roberto.linger;
assert unit.Install.WantedBy == [ "default.target" ];
assert unit.Service.WorkingDirectory == "%h" && unit.Service.UMask == "0077";
assert unit.Service.StandardOutput == "null";
assert lib.elem "T3CODE_TAILSCALE_SERVE=false" unit.Service.Environment;
assert lib.hasPrefix "PATH=${profileBin}:" (builtins.head unit.Service.Environment);
assert
  lib.toList unit.Service.ExecStart == [
    "${bin} serve --no-browser --host 127.0.0.1 --port ${toString port}"
  ];
assert server.package.providerPackages == [ ];
assert !opensPort networking.firewall;
assert !lib.any opensPort (builtins.attrValues networking.firewall.interfaces);
assert !kellanved.config.home-manager.users.roberto.programs.t3code.server.enable;
pkgs.testers.runNixOSTest {
  name = "t3code-dancer";

  nodes.server = { pkgs, ... }: {
    virtualisation.memorySize = 1536;
    users.users.roberto = {
      isNormalUser = true;
      uid = 1000;
      inherit (users.users.roberto) linger;
      packages = [
        server.package
        home.programs.codex.package
        home.programs.antigravity-cli.package
      ];
    };
    # Boot the production user service in a disposable VM, without Dancer's
    # disks, credentials, or tailnet. The real unlock and overlay need Dancer.
    systemd.user.services.t3code = {
      description = unit.Unit.Description;
      after = unit.Unit.After;
      wantedBy = unit.Install.WantedBy;
      serviceConfig = unit.Service;
    };
    systemd.tmpfiles.rules = [
      "d /home/roberto/.t3 0700 roberto users -"
      "d /home/roberto/.t3/userdata 0700 roberto users -"
      "C /home/roberto/.t3/userdata/settings.json 0600 roberto users - ${settings}"
    ];
    services.openssh = {
      enable = true;
      openFirewall = false;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };
    environment.systemPackages = [
      pkgs.curl
      pkgs.jq
      pkgs.openssh
      pkgs.python3
    ];
  };

  testScript = ''
    server.start()
    server.wait_for_unit("sshd.service")
    server.wait_for_unit("user@1000.service")
    server.wait_until_succeeds("curl -fsS http://127.0.0.1:3773/api/auth/session | jq -e '.authenticated == false'")
    server.succeed("loginctl show-user roberto -p Sessions -p Linger | grep -Fx 'Linger=yes'")
    # systemd 262 registers the lingering user manager as a manager session.
    server.succeed("for session in $(loginctl list-sessions --no-legend | awk '$2 == 1000 {print $1}'); do loginctl show-session \"$session\" -p Class --value | grep -Fx manager || exit 1; done")
    server.succeed("test \"$(ss -Hltn 'sport = :3773' | awk '{print $4}')\" = 127.0.0.1:3773")

    server.succeed("umask 077; mkdir /run/t3-test; ssh-keygen -q -t ed25519 -N \"\" -f /run/t3-test/key")
    server.succeed("install -d -o roberto -g users -m 700 /home/roberto/.ssh; install -o roberto -g users -m 600 /run/t3-test/key.pub /home/roberto/.ssh/authorized_keys")
    server.succeed("umask 077; printf '127.0.0.1 %s\\n' \"$(< /etc/ssh/ssh_host_ed25519_key.pub)\" > /run/t3-test/known_hosts")
    server.succeed("ssh -fN -i /run/t3-test/key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/run/t3-test/known_hosts -o ExitOnForwardFailure=yes -L 127.0.0.1:13773:127.0.0.1:3773 roberto@127.0.0.1")

    service = "runuser -u roberto -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user"
    provider_path = "runuser -u roberto -- env PATH=${profileBin}:/run/current-system/sw/bin"
    server.succeed(provider_path + " codex --version")
    server.succeed(provider_path + " agy --version")
    server.succeed("umask 077; " + provider_path + " t3 auth pairing create --ttl 5m --base-url http://127.0.0.1:13773 --json > /run/t3-test/pairing.json")
    server.succeed("python3 ${browser} pair")
    server.succeed("test \"$(stat -c '%U %a' /home/roberto/.t3/userdata/statev2.sqlite)\" = 'roberto 600'")
    server.succeed("! journalctl -b _UID=1000 --user-unit=t3code | grep -F '/pair#token='")

    server.succeed(service + " restart t3code.service")
    server.wait_until_succeeds("python3 ${browser} resume")
    server.succeed("jq -e '.enableProviderUpdateChecks == false and .defaultTheme == \"dark\"' /home/roberto/.t3/userdata/settings.json")
  '';
}
