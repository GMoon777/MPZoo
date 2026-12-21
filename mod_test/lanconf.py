"""The two test PCs of the automatic benches. The real values are read from lan_local.json, next to this file, which is
not part of the repository (copy lan_local.example.json and fill it in):
  pc1   address of this PC (the host), as PC 2 reaches it
  pc2   address of the second PC (the guest), reached by SSH with a key
  user  account used on PC 2"""
import json, os
_c = {"pc1": "192.168.0.10", "pc2": "192.168.0.11", "user": "player2"}
_p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lan_local.json")
if os.path.exists(_p):
    _c.update(json.load(open(_p, encoding="utf8")))
PC1, PC2, USER = _c["pc1"], _c["pc2"], _c["user"]
if __name__ == "__main__":
    print(USER + "@" + PC2)
