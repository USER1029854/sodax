#!/usr/bin/env python3
"""Etherscan V2 + RPC helper for contract audit graph resolution."""
import json, sys, time, urllib.request, urllib.parse, os
from web3 import Web3

import os
ESKEY = os.environ.get("ETHERSCAN_V2_KEY", "")  # set via env; not committed
ES_V2 = "https://api.etherscan.io/v2/api"

CHAINS = {
    "bsc":      {"id": 56,    "rpcs": ["https://bsc.publicnode.com","https://bsc-rpc.publicnode.com","https://bsc.meowrpc.com","https://bsc-dataseed1.defibit.io","https://bsc-dataseed.bnbchain.org","https://bsc-dataseed1.bnbchain.org","https://bsc-dataseed1.ninicoin.io"]},
    "arbitrum": {"id": 42161, "rpcs": ["https://arbitrum.publicnode.com","https://arb1.arbitrum.io/rpc","https://1rpc.io/arb"]},
    "base":     {"id": 8453,  "rpcs": ["https://base.publicnode.com","https://mainnet.base.org","https://1rpc.io/base"]},
    "ethereum": {"id": 1,     "rpcs": ["https://ethereum.publicnode.com","https://eth.llamarpc.com","https://1rpc.io/eth"]},
    "sonic":    {"id": 146,   "rpcs": ["https://rpc.soniclabs.com","https://sonic.drpc.org","https://rpc.ankr.com/sonic_mainnet"]},
    "optimism": {"id": 10,    "rpcs": ["https://optimism.publicnode.com","https://mainnet.optimism.io"]},
    "polygon":  {"id": 137,   "rpcs": ["https://polygon-bor-rpc.publicnode.com","https://polygon-rpc.com"]},
    "avalanche":{"id": 43114, "rpcs": ["https://avalanche-c-chain-rpc.publicnode.com","https://api.avax.network/ext/bc/C/rpc"]},
    "nibiru":   {"id": 6900,  "rpcs": ["https://evm-rpc.nibiru.fi"]},
}

def es_get(chain, params, retries=4):
    p = dict(params); p["chainid"] = CHAINS[chain]["id"]; p["apikey"] = ESKEY
    url = ES_V2 + "?" + urllib.parse.urlencode(p)
    last=None
    for i in range(retries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent":"audit"})
            with urllib.request.urlopen(req, timeout=40) as r:
                return json.loads(r.read().decode())
        except Exception as e:
            last=e; time.sleep(1.5*(i+1))
    return {"status":"0","message":"ERR","result":str(last)}

_w3cache={}
def w3(chain):
    if chain in _w3cache: return _w3cache[chain]
    for rpc in CHAINS[chain]["rpcs"]:
        try:
            w=Web3(Web3.HTTPProvider(rpc, request_kwargs={"timeout":30}))
            if w.eth.chain_id==CHAINS[chain]["id"]:
                _w3cache[chain]=w; return w
        except Exception:
            continue
    raise RuntimeError(f"no rpc for {chain}")

def rpc(chain, method, params, retries=4):
    """raw json-rpc via requests to whichever rpc works"""
    import urllib.request
    body=json.dumps({"jsonrpc":"2.0","method":method,"params":params,"id":1}).encode()
    last=None
    for rpcurl in CHAINS[chain]["rpcs"]:
        for i in range(2):
            try:
                req=urllib.request.Request(rpcurl, data=body, headers={"Content-Type":"application/json","User-Agent":"audit"})
                with urllib.request.urlopen(req, timeout=30) as r:
                    j=json.loads(r.read().decode())
                    if "result" in j: return j["result"]
                    last=j.get("error")
            except Exception as e:
                last=e; time.sleep(1)
    raise RuntimeError(f"rpc {method} failed: {last}")

def storage(chain, addr, slot):
    if isinstance(slot,int): slot=hex(slot)
    return rpc(chain,"eth_getStorageAt",[Web3.to_checksum_address(addr), slot, "latest"])

def code(chain, addr):
    return rpc(chain,"eth_getCode",[Web3.to_checksum_address(addr),"latest"])

def selector(sig):
    return Web3.keccak(text=sig)[:4].hex()

def call(chain, to, data, frm=None, value=0):
    tx={"to":Web3.to_checksum_address(to),"data":data if data.startswith("0x") else "0x"+data}
    if frm: tx["from"]=Web3.to_checksum_address(frm)
    if value: tx["value"]=hex(value)
    return rpc(chain,"eth_call",[tx,"latest"])

def addr_from_slot(word):
    """extract address from 32-byte storage word"""
    w=word[2:] if word.startswith("0x") else word
    return Web3.to_checksum_address("0x"+w[-40:])

if __name__=="__main__":
    cmd=sys.argv[1]
    if cmd=="storage":
        print(storage(sys.argv[2],sys.argv[3],sys.argv[4]))
    elif cmd=="code":
        print(code(sys.argv[2],sys.argv[3])[:80],"... len",len(code(sys.argv[2],sys.argv[3])))
    elif cmd=="sel":
        print(selector(sys.argv[2]))
    elif cmd=="call":
        frm=sys.argv[5] if len(sys.argv)>5 else None
        print(call(sys.argv[2],sys.argv[3],sys.argv[4],frm))
