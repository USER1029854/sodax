"""Simulate a call from an arbitrary unprivileged address via eth_call.
Reports success (+return) or revert (+decoded reason)."""
import esc, json, sys
from web3 import Web3
from eth_abi import encode as abi_encode
UNPRIV="0x00000000000000000000000000000000DeaDBeef"
KNOWN_ERR={"0x118cdaa7":"OwnableUnauthorizedAccount(address)","0x1e4fbdf7":"OwnableInvalidOwner(address)",
 "0x11011294":"InsufficientValue()","0xd92e233d":"ZeroAddress()","0x4c9c8ce3":"ERC1967InvalidImplementation(address)",
 "0xe07c8dba":"UUPSUnauthorizedCallContext()","0xf92ee8a9":"InvalidInitialization()","0x90b8ec18":"TransferFailed()",
 "0xfb8f41b2":"ERC20InsufficientAllowance","0xe450d38c":"ERC20InsufficientBalance","0x8f4eb604":"RateLimitExceeded?"}
def decode_revert(data):
    if not data or data=="0x": return "(empty revert / require without msg)"
    d=data[2:] if data.startswith("0x") else data
    if d.startswith("08c379a0"):  # Error(string)
        try:
            raw=bytes.fromhex(d[8:])
            off=int.from_bytes(raw[:32],'big'); ln=int.from_bytes(raw[32:64],'big')
            return "Error(string): "+raw[64:64+ln].decode('utf8','replace')
        except: return "Error(string) <undecodable> "+d[:80]
    if d.startswith("4e487b71"):
        return "Panic(0x"+d[8+62:8+64]+")"
    sel="0x"+d[:8]
    return "custom error "+KNOWN_ERR.get(sel, sel)
def sim(chain, to, sig, args, frm=UNPRIV, value=0, abi_types=None):
    # build calldata: sig like "recvMessage(uint256,bytes,uint256,bytes,bytes[])"
    sel=esc.selector(sig)
    types=sig[sig.index("(")+1:sig.rindex(")")]
    tlist=[t for t in split_types(types)] if types else []
    data="0x"+sel+ (abi_encode(tlist,args).hex() if tlist else "")
    tx={"to":Web3.to_checksum_address(to),"data":data,"from":Web3.to_checksum_address(frm)}
    if value: tx["value"]=hex(value)
    try:
        res=esc.rpc(chain,"eth_call",[tx,"latest"])
        return {"sig":sig,"from":frm,"result":"SUCCESS","return":res}
    except Exception as e:
        msg=str(e)
        # try to pull data
        import re
        m=re.search(r"'data': '(0x[0-9a-fA-F]*)'", msg)
        rd=m.group(1) if m else ""
        return {"sig":sig,"from":frm,"result":"REVERT","reason":decode_revert(rd) if rd else msg[:160]}
def split_types(types):
    # simple top-level comma split (handles no nested tuples here)
    out=[];depth=0;cur=""
    for ch in types:
        if ch=='(' : depth+=1;cur+=ch
        elif ch==')': depth-=1;cur+=ch
        elif ch==',' and depth==0: out.append(cur);cur=""
        else: cur+=ch
    if cur: out.append(cur)
    return out
if __name__=="__main__":
    spec=json.load(open(sys.argv[1]))
    outs=[]
    for s in spec:
        r=sim(s["chain"],s["to"],s["sig"],s.get("args",[]),s.get("from",UNPRIV),s.get("value",0))
        r["label"]=s.get("label","")
        outs.append(r); print(json.dumps(r))
    json.dump(outs, open(sys.argv[2],"w"), indent=2) if len(sys.argv)>2 else None
