"""Fetch verified source for (chain,addr) and extract into <outdir>. Returns summary.
Usage: fetch_src.py <chain> <addr> <outdir>"""
import esc, json, sys, os, re
def sanitize(p):
    p=p.replace("\\","/"); p=re.sub(r'^[A-Za-z]:','',p)
    parts=[x for x in p.split("/") if x not in ("","..",".")]
    return "/".join(parts) if parts else "Contract.sol"
def fetch(chain, addr, outdir):
    j=esc.es_get(chain,{"module":"contract","action":"getsourcecode","address":addr})
    r=j["result"][0]
    src=r.get("SourceCode","")
    name=r.get("ContractName","Contract")
    meta={k:r.get(k,"") for k in ["ContractName","CompilerVersion","EVMVersion","OptimizationUsed","Runs","LicenseType","Proxy","Implementation","ConstructorArguments"]}
    meta["_source_address"]=esc.Web3.to_checksum_address(addr); meta["_chain"]=chain
    if not src:
        return {"name":name,"verified":False,"addr":addr}
    files={}
    if src.startswith("{{") and src.endswith("}}"):
        obj=json.loads(src[1:-1])
        for path,v in obj.get("sources",{}).items(): files[sanitize(path)]=v.get("content","")
        meta["settings"]=obj.get("settings",{}); meta["language"]=obj.get("language","")
    elif src.strip().startswith("{") and '"sources"' in src:
        obj=json.loads(src)
        for path,v in obj.get("sources",{}).items(): files[sanitize(path)]=v.get("content","")
        meta["settings"]=obj.get("settings",{})
    else:
        files[name+".sol"]=src
    os.makedirs(outdir,exist_ok=True); written=[]
    for path,content in files.items():
        full=os.path.join(outdir,path); os.makedirs(os.path.dirname(full),exist_ok=True)
        open(full,"w").write(content); written.append(path)
    json.dump(meta,open(os.path.join(outdir,"_metadata.json"),"w"),indent=2)
    return {"name":name,"verified":True,"num_files":len(written),"outdir":outdir,"compiler":meta.get("CompilerVersion"),"license":meta.get("LicenseType")}
if __name__=="__main__":
    print(json.dumps(fetch(sys.argv[1],sys.argv[2],sys.argv[3]),indent=2))
