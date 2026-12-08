#!/opt/patroni/bin/python
"""Healthy when Patroni's GET /health answers 200: PostgreSQL is running, as leader or replica."""
import os
import ssl
import sys
import urllib.request

import yaml


def main() -> None:
    with open("/etc/patroni.yml", encoding="utf-8") as handle:
        config = yaml.safe_load(handle) or {}
    restapi = config.get("restapi") or {}
    listen = os.environ.get("PATRONI_RESTAPI_LISTEN") or restapi.get("listen") or "127.0.0.1:8008"
    host, port = listen.split(",")[0].strip().rsplit(":", 1)
    host = host.strip("[]")
    host = {"0.0.0.0": "127.0.0.1", "": "127.0.0.1", "*": "127.0.0.1", "::": "::1"}.get(host, host)
    if ":" in host:
        host = f"[{host}]"

    context = None
    scheme = "http"
    if os.environ.get("PATRONI_RESTAPI_CERTFILE") or restapi.get("certfile"):
        scheme = "https"
        # A local liveness probe: the certificate is issued for the advertised name.
        context = ssl._create_unverified_context()
        ctl = config.get("ctl") or {}
        if ctl.get("certfile"):
            context.load_cert_chain(ctl["certfile"], ctl.get("keyfile"))

    # Never send a local probe through an HTTP proxy inherited from the environment.
    handlers = [urllib.request.ProxyHandler({})]
    if context:
        handlers.append(urllib.request.HTTPSHandler(context=context))
    urllib.request.build_opener(*handlers).open(f"{scheme}://{host}:{port}/health", timeout=4)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # any failure means unhealthy
        print(f"unhealthy: {error}", file=sys.stderr)
        sys.exit(1)
