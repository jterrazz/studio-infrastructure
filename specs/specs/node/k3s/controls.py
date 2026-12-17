"""Check the running server locally. Only failed control names leave the node."""

import json
import re
import ssl
import subprocess
import urllib.error
import urllib.request
from pathlib import Path


def check(ok, name):
    if not ok:
        print(name)


def output(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL)


def files(paths, mask, control):
    entries = list(paths)
    check(entries, control)
    for path in entries:
        stat = path.stat()
        check(not (stat.st_uid or stat.st_gid or stat.st_mode & mask), control)


root = Path("/var/lib/rancher/k3s")
agent = root / "agent"
server = root / "server"
config = Path("/etc/rancher/k3s")
files(
    [config / name for name in ("config.yaml", "token", "k3s.yaml")],
    0o177,
    "server configuration",
)
for key, value in (
    ("kernel/panic", 10),
    ("kernel/panic_on_oops", 1),
    ("vm/overcommit_memory", 1),
    ("vm/panic_on_oom", 0),
):
    check(int((Path("/proc/sys") / key).read_text()) == value, key)
check((server / "logs/audit.log").stat().st_size, "audit log")
files(
    (
        p
        for p in Path("/var/lib/cni/networks").rglob("*")
        if p.is_file() and p.name != "lock"
    ),
    0o177,
    "CNI",
)
files([server / "db", server / "tls", server / "logs"], 0o077, "server directories")
files(
    [server / "db/state.db", Path("/etc/systemd/system/k3s.service")],
    0o022,
    "SQLite and unit",
)
files(
    [server / "token", server / "cred/encryption-config.json"],
    0o177,
    "server credentials",
)
files(
    [
        config / name
        for name in ("authentication.yaml", "pod-security.yaml", "audit-policy.yaml")
    ],
    0o177,
    "API configuration",
)
files(
    [
        server / f"cred/{name}.kubeconfig"
        for name in ("admin", "scheduler", "controller")
    ],
    0o177,
    "control plane",
)
files((server / "tls").rglob("*.crt"), 0o133, "certificates")
files((server / "tls").rglob("*.key"), 0o177, "private keys")
files(
    [
        agent / name
        for name in (
            "client-ca.crt",
            "kubelet.kubeconfig",
            "kubeproxy.kubeconfig",
            "serving-kubelet.key",
        )
    ],
    0o177,
    "agent credentials",
)
files((agent / "etc/kubelet.conf.d").glob("*.conf"), 0o177, "kubelet configuration")


def running(component):
    invocation = output(
        "systemctl", "show", "k3s", "-p", "InvocationID", "--value"
    ).strip()
    check(re.fullmatch("[0-9a-f]{32}", invocation), "systemd invocation")
    line = output(
        "journalctl",
        "--no-pager",
        "-o",
        "cat",
        f"_SYSTEMD_INVOCATION_ID={invocation}",
        "-g",
        f"Running {component} ",
        "-n",
        "1",
    )
    flags = dict(re.findall(r'--([a-z-]+)=([^ "\n]+)', line))
    check(flags, component)
    return flags


def strong(suites):
    return bool(suites) and all(
        re.fullmatch(
            "TLS_ECDHE_(RSA|ECDSA)_WITH_(AES_(128|256)_GCM_SHA(256|384)|CHACHA20_POLY1305(_SHA256)?)",
            suite,
        )
        for suite in suites
    )


api = running("kube-apiserver")
controller = running("kube-controller-manager")
scheduler = running("kube-scheduler")
for flags in (api, controller, scheduler):
    check(
        flags.get("profiling") == "false" and flags.get("bind-address") == "127.0.0.1",
        "loopback and profiling",
    )
for key in (
    "kubelet-client-certificate",
    "kubelet-client-key",
    "kubelet-certificate-authority",
    "service-account-key-file",
    "service-account-signing-key-file",
    "tls-cert-file",
    "tls-private-key-file",
    "client-ca-file",
    "encryption-provider-config",
    "audit-policy-file",
    "audit-log-path",
):
    check(Path(api.get(key, "")).is_file(), key)
check(
    "token-auth-file" not in api and api.get("anonymous-auth") == "false",
    "authentication",
)
check(api.get("authorization-mode") == "Node,RBAC", "authorization")
check(
    api.get("service-account-lookup", "true") == "true"
    and api.get("service-account-extend-token-expiration") == "false",
    "token lifespan",
)
check(api.get("request-timeout", "1m0s") in ("1m", "1m0s", "60s"), "request timeout")
check(strong(api.get("tls-cipher-suites", "").split(",")), "API ciphers")
plugins = set(api.get("enable-admission-plugins", "").split(","))
check(
    {"NodeRestriction", "EventRateLimit", "DenyServiceExternalIPs"} <= plugins
    and "AlwaysAdmit" not in plugins
    and not api.get("disable-admission-plugins"),
    "admission",
)
for key, value in (("maxage", "30"), ("maxbackup", "10"), ("maxsize", "100")):
    check(api.get(f"audit-log-{key}") == value, f"audit {key}")
check(
    controller.get("use-service-account-credentials") == "true"
    and controller.get("terminated-pod-gc-threshold") == "100",
    "controller",
)
for key in ("root-ca-file", "service-account-private-key-file"):
    check(Path(controller.get(key, "")).is_file(), key)
check(
    "RotateKubeletServerCertificate=false" not in controller.get("feature-gates", ""),
    "controller rotation",
)
ctx = ssl.create_default_context(cafile=str(server / "tls/server-ca.crt"))
try:
    urllib.request.urlopen("https://127.0.0.1:6443/api", context=ctx, timeout=4)
except urllib.error.HTTPError as error:
    check(error.code == 401, "anonymous discovery")
else:
    print("anonymous discovery")

node = (
    output("k3s", "kubectl", "get", "nodes", "-o", "name").strip().removeprefix("node/")
)
k = json.loads(
    output("k3s", "kubectl", "get", f"--raw=/api/v1/nodes/{node}/proxy/configz")
)["kubeletconfig"]
auth = k["authentication"]
check(
    auth["anonymous"]["enabled"] is False
    and auth["webhook"]["enabled"]
    and auth["x509"]["clientCAFile"] == str(agent / "client-ca.crt"),
    "kubelet authentication",
)
check(
    k["authorization"]["mode"] == "Webhook" and not k.get("readOnlyPort"),
    "kubelet access",
)
check(
    k["streamingConnectionIdleTimeout"] == "5m0s"
    and k["makeIPTablesUtilChains"]
    and k["eventRecordQPS"] > 0,
    "kubelet limits",
)
check(
    k["protectKernelDefaults"] and k["seccompDefault"] and k["podPidsLimit"] == 4096,
    "pod limits",
)
check(
    strong(k["tlsCipherSuites"])
    and all(Path(k[key]).is_file() for key in ("tlsCertFile", "tlsPrivateKeyFile")),
    "kubelet TLS",
)
check(
    k.get("rotateCertificates", True)
    and k.get("featureGates", {}).get("RotateKubeletServerCertificate", True),
    "rotation",
)
sockets = output("ss", "-Hntl", "sport", "=", ":10249").splitlines()
check(
    sockets and all(row.split()[3] == "127.0.0.1:10249" for row in sockets),
    "proxy metrics",
)


def objects(resource):
    return json.loads(output("k3s", "kubectl", "get", resource, "-A", "-o", "json"))[
        "items"
    ]


namespaces = {item["metadata"]["name"] for item in objects("namespaces")}
baseline = set()
for policy in objects("networkpolicies"):
    ns = policy["metadata"]["namespace"]
    spec = policy["spec"]
    required = {"Ingress"} if ns == "kube-system" else {"Ingress", "Egress"}
    if (
        not spec["podSelector"]
        and required <= set(spec["policyTypes"])
        and not spec.get("ingress")
        and not spec.get("egress")
    ):
        baseline.add(ns)
check(namespaces and baseline == namespaces, "default deny")
pods = objects("pods")
check(pods, "workload inventory")
for pod in pods:
    ns = pod["metadata"]["namespace"]
    if ns == "kube-system":
        continue
    check(ns != "default", "default namespace")
    spec = pod["spec"]
    check(
        not any(
            c.get("securityContext", {}).get("privileged")
            for name in ("containers", "initContainers", "ephemeralContainers")
            for c in spec.get(name, [])
        ),
        "privileged container",
    )
    if spec["serviceAccountName"] == "default":
        check(
            spec.get("automountServiceAccountToken") is False
            and not any(
                "serviceAccountToken" in source
                for volume in spec.get("volumes", [])
                for source in volume.get("projected", {}).get("sources", [])
            ),
            "default account token",
        )
for binding in objects("clusterrolebindings"):
    if binding["roleRef"]["name"] == "cluster-admin":
        for subject in binding.get("subjects", []):
            check(
                (subject["kind"] == "Group" and subject["name"] == "system:masters")
                or (
                    subject["kind"] == "ServiceAccount"
                    and subject.get("namespace") == "kube-system"
                    and subject["name"]
                    in ("helm-traefik", "helm-traefik-crd", "helm-gateway-api-crd")
                ),
                "cluster admin",
            )
