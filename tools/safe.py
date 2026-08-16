"""Resolve a Gnosis Safe: singleton, owners, threshold, guard, modules, nonce, version."""
import esc, json, sys
from web3 import Web3
GUARD_SLOT="0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8"  # keccak("guard_manager.guard.address")
FALLBACK_SLOT="0x6c9a6c4a39284e37ed1cf53d337577d14212a4870fb976a4366c693b939918d5" # keccak("fallback_manager.handler.address")
def safe(chain, addr):
    o={"chain":chain,"address":Web3.to_checksum_address(addr)}
    s0=esc.storage(chain,addr,0)  # singleton/masterCopy
    o["singleton"]=esc.addr_from_slot(s0) if int(s0,16)!=0 else ""
    g=esc.storage(chain,addr,GUARD_SLOT); o["guard"]=esc.addr_from_slot(g) if int(g,16)!=0 else "(none)"
    fb=esc.storage(chain,addr,FALLBACK_SLOT); o["fallback_handler"]=esc.addr_from_slot(fb) if int(fb,16)!=0 else "(none)"
    def c(sig, decode):
        try:
            r=esc.call(chain,addr,"0x"+esc.selector(sig))
            if decode=="uint": return int(r,16)
            if decode=="addr": return esc.addr_from_slot(r)
            if decode=="str":
                b=bytes.fromhex(r[2:]); ln=int.from_bytes(b[32:64],'big'); return b[64:64+ln].decode()
            if decode=="addr[]":
                b=bytes.fromhex(r[2:]); n=int.from_bytes(b[32:64],'big')
                return [Web3.to_checksum_address("0x"+b[64+i*32+12:64+i*32+32].hex()) for i in range(n)]
            return r
        except Exception as e: return f"<err {str(e)[:40]}>"
    o["VERSION"]=c("VERSION()","str")
    o["threshold"]=c("getThreshold()","uint")
    o["nonce"]=c("nonce()","uint")
    o["owners"]=c("getOwners()","addr[]")
    # modules paginated
    try:
        SENT="0x0000000000000000000000000000000000000001"
        data="0x"+esc.selector("getModulesPaginated(address,uint256)")+ \
             SENT[2:].rjust(64,"0")+hex(50)[2:].rjust(64,"0")
        r=esc.call(chain,addr,data)
        b=bytes.fromhex(r[2:]); off=int.from_bytes(b[0:32],'big'); n=int.from_bytes(b[off:off+32],'big')
        mods=[Web3.to_checksum_address("0x"+b[off+32+i*32+12:off+32+i*32+32].hex()) for i in range(n)]
        o["modules"]=mods if mods else "(none)"
    except Exception as e: o["modules"]=f"<err {str(e)[:40]}>"
    return o
if __name__=="__main__":
    print(json.dumps(safe(sys.argv[1],sys.argv[2]),indent=2))
