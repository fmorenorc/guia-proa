// Public browser configuration. Never add private keys here.
const BASE="https://jxltffzumijtgxvrzelp.supabase.co";
const KEY="sb_publishable_okjjkAmdm_xRwBZjXkwf_g_9laNJVfA";
let session=null;
async function request(path,{method="GET",body,headers={},binary=false,auth=true}={}){
 const h={apikey:KEY,...headers};
 if(auth&&session)h.Authorization="Bearer "+session.access_token;
 if(body!==undefined&&!(body instanceof Blob)&&!(body instanceof FormData)){h["Content-Type"]="application/json";body=JSON.stringify(body)}
 let r;
 try{r=await fetch(BASE+path,{method,headers:h,body,cache:"no-store"});}
 catch(e){const target=path.startsWith("/storage/")?"almacenamiento de PDF":path.startsWith("/auth/")?"inicio de sesión":"base de datos";const err=new Error("No se pudo conectar con "+target+" ("+method+"). "+(path.includes("/rpc/")?"Operación: "+path.split("/rpc/")[1]+". ":"")+(method==="GET"?"":"No se ha podido confirmar si se guardó el cambio. ")+"Detalle: "+e.message);err.networkFailure=true;throw err;}

 if(!r.ok){let e;try{e=await r.json()}catch{};throw new Error("HTTP "+r.status+": "+(e?.message||e?.msg||e?.error_description||e?.error||"Error de Supabase"))}
 if(binary)return r.blob();if(r.status===204)return null;
 const t=await r.text();return t?JSON.parse(t):null;
}
const rest=(table,query="",opts={})=>request("/rest/v1/"+table+(query?"?"+query:""),opts);
const rpc=(name,body={})=>request("/rest/v1/rpc/"+name,{method:"POST",body});
const storagePath=p=>p.split("/").map(encodeURIComponent).join("/");
async function pdfBlob(path){return request("/storage/v1/object/authenticated/protocolos/"+storagePath(path),{binary:true})}
async function pdfOpen(path,download=false,title="protocolo"){
 const blob=await pdfBlob(path);const url=URL.createObjectURL(new Blob([blob],{type:"application/pdf"}));
 const a=document.createElement("a");a.href=url;
 if(download)a.download=title.replace(/[^\p{L}\p{N} _-]/gu,"_")+".pdf";
 else{a.target="_blank";a.rel="noopener noreferrer"}
 document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),120000);
}
