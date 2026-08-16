import esc, json, sys
from web3 import Web3
EIP1967_IMPL="0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc"
EIP1967_ADMIN="0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103"
EIP1967_BEACON="0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50"
def resolve(chain, addr):
    out={"chain":chain,"address":Web3.to_checksum_address(addr)}
    try:
        c=esc.code(chain,addr)
    except Exception as e:
        c="0x"; out["code_err"]=str(e)
    out["is_contract"]= (c not in ("0x","0x0","")) and len(c)>2
    out["code_size"]=(len(c)-2)//2 if c.startswith("0x") else 0
    if not out["is_contract"]:
        out["type"]="EOA"; return out
    # source
    try:
        j=esc.es_get(chain,{"module":"contract","action":"getsourcecode","address":addr})
        r=j.get("result",[{}])[0] if isinstance(j.get("result"),list) else {}
    except Exception as e:
        r={}; out["src_err"]=str(e)
    out["contract_name"]=r.get("ContractName","")
    out["verified"]= bool(r.get("SourceCode"))
    out["es_proxy"]=r.get("Proxy","0")
    out["es_impl"]=r.get("Implementation","") or ""
    out["compiler"]=r.get("CompilerVersion","")
    # eip1967 slots
    try:
        impl=esc.storage(chain,addr,EIP1967_IMPL)
        admin=esc.storage(chain,addr,EIP1967_ADMIN)
        beacon=esc.storage(chain,addr,EIP1967_BEACON)
        out["slot_impl"]=esc.addr_from_slot(impl) if int(impl,16)!=0 else ""
        out["slot_admin"]=esc.addr_from_slot(admin) if int(admin,16)!=0 else ""
        out["slot_beacon"]=esc.addr_from_slot(beacon) if int(beacon,16)!=0 else ""
    except Exception as e:
        out["slot_err"]=str(e)
    return out
if __name__=="__main__":
    chain=sys.argv[1]
    for a in sys.argv[2:]:
        print(json.dumps(resolve(chain,a)))
