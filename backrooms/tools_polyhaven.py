# tools_polyhaven.py — telecharge des modeles Poly Haven (CC0) en glTF 1k, textures comprises :
#   python3 -I tools_polyhaven.py <dossier assets/furniture> id1 id2 ...
# Chaque modele va dans <dossier>/<id>/<id>_1k.gltf (+ .bin et textures/), comme ceux deja en place.
import json, os, sys, urllib.request

def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "backrooms-setup"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()

def main():
    out = sys.argv[1]
    for mid in sys.argv[2:]:
        files = json.loads(get("https://api.polyhaven.com/files/" + mid))
        g = files["gltf"]["1k"]["gltf"]
        dst = os.path.join(out, mid)
        os.makedirs(dst, exist_ok=True)
        with open(os.path.join(dst, os.path.basename(g["url"])), "wb") as f:
            f.write(get(g["url"]))
        for rel, inc in g.get("include", {}).items():
            p = os.path.normpath(os.path.join(dst, rel))
            if not p.startswith(os.path.normpath(dst)):
                continue
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(get(inc["url"]))
        print("OK", mid)

main()
