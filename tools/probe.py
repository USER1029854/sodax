"""Probe a contract: fetch ABI (from impl if proxy), call all zero-arg view fns on the live address.
Usage: probe.py <chain> <live_addr> [abi_addr]  (abi_addr defaults to live_addr)"""
import esc, json, sys
from web3 import Web3
def get_abi(chain, addr):
    j=esc.es_get(chain,{"module":"contract","action":"getabi","address":addr})
    if j.get("status")=="1":
        return json.loads(j["result"])
    return None
def probe(chain, live, abi_addr=None):
    abi_addr=abi_addr or live
    abi=get_abi(chain, abi_addr)
    if not abi: return {"error":"no ABI","abi_addr":abi_addr}
    w=esc.w3(chain)
    c=w.eth.contract(address=Web3.to_checksum_address(live), abi=abi)
    results={}; addrs=set()
    for item in abi:
        if item.get("type")!="function": continue
        if item.get("stateMutability") not in ("view","pure"): continue
        if item.get("inputs"): continue
        name=item["name"]
        try:
            val=getattr(c.functions,name)().call()
        except Exception as e:
            results[name]=f"<revert/err: {str(e)[:60]}>"; continue
        # stringify
        def norm(v):
            if isinstance(v,bytes): return "0x"+v.hex()
            if isinstance(v,(list,tuple)): return [norm(x) for x in v]
            return v
        nv=norm(val)
        results[name]=nv
        # collect address-shaped
        outs=item.get("outputs",[])
        for i,o in enumerate(outs):
            if o.get("type")=="address":
                a = val[i] if isinstance(val,(list,tuple)) else val
                if isinstance(a,str) and int(a,16)!=0: addrs.add(Web3.to_checksum_address(a))
    return {"chain":chain,"live":live,"abi_addr":abi_addr,"getters":results,"referenced_addresses":sorted(addrs)}
if __name__=="__main__":
    chain=sys.argv[1]; live=sys.argv[2]; abi=sys.argv[3] if len(sys.argv)>3 else None
    print(json.dumps(probe(chain,live,abi),indent=2,default=str))
