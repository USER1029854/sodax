#!/usr/bin/env python3
"""Extract verified source from an Etherscan getsourcecode JSON into a directory tree.
Usage: extract.py <getsourcecode.json> <outdir>
Prints a summary JSON with file list + metadata."""
import json, sys, os, re

def sanitize(p):
    # keep relative path structure but strip leading slashes / .. and drive
    p = p.replace("\\","/")
    p = re.sub(r'^[A-Za-z]:','',p)
    parts=[x for x in p.split("/") if x not in ("","..",".")]
    return "/".join(parts) if parts else "Contract.sol"

def main():
    jf, outdir = sys.argv[1], sys.argv[2]
    with open(jf) as f: j=json.load(f)
    r=j["result"][0]
    src=r.get("SourceCode","")
    name=r.get("ContractName","Contract")
    meta={k:r.get(k,"") for k in ["ContractName","CompilerVersion","EVMVersion","OptimizationUsed","Runs","LicenseType","Proxy","Implementation","ConstructorArguments"]}
    files={}
    if src.startswith("{{") and src.endswith("}}"):
        obj=json.loads(src[1:-1])
        sources=obj.get("sources",{})
        for path,v in sources.items():
            files[sanitize(path)]=v.get("content","")
        meta["settings"]=obj.get("settings",{})
        meta["language"]=obj.get("language","")
    elif src.strip().startswith("{") and '"sources"' in src:
        obj=json.loads(src)
        for path,v in obj.get("sources",{}).items():
            files[sanitize(path)]=v.get("content","")
        meta["settings"]=obj.get("settings",{})
    else:
        # single file (may be flattened)
        files[name+".sol"]=src
    os.makedirs(outdir, exist_ok=True)
    written=[]
    for path,content in files.items():
        full=os.path.join(outdir,path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full,"w") as f: f.write(content)
        written.append(path)
    with open(os.path.join(outdir,"_metadata.json"),"w") as f:
        json.dump(meta,f,indent=2)
    print(json.dumps({"name":name,"num_files":len(written),"files":sorted(written),"proxy":meta.get("Proxy"),"impl":meta.get("Implementation"),"compiler":meta.get("CompilerVersion")},indent=2))

if __name__=="__main__": main()
