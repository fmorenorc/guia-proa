// Public browser configuration. Never add private keys here.
const BASE="https://jxltffzumijtgxvrzelp.supabase.co";
const KEY="sb_publishable_okjjkAmdm_xRwBZjXkwf_g_9laNJVfA";
let session=null;
let refreshPending=null;
function sessionExpiry(s){
 if(Number.isFinite(Number(s?.expires_at))&&Number(s?.expires_at)>0)return Number(s.expires_at);
 try{const p=s.access_token.split(".")[1].replace(/-/g,"+").replace(/_/g,"/");return Number(JSON.parse(atob(p)).exp)||0}catch{return 0}
}
async function ensureSession(force=false,oldToken=null){
 if(!session?.access_token)throw Error("La sesión de administrador no está disponible. Cierra sesión y vuelve a entrar.");
 if(refreshPending){await refreshPending;if(!session?.access_token)throw Error("Vuelve a iniciar sesión.");return session;}
 if(force&&oldToken&&session.access_token!==oldToken)return session;
 if(!force&&sessionExpiry(session)>Date.now()/1000+90)return session;
 const previous=session;
 if(!previous.refresh_token)throw Error("La sesión ha caducado. Cierra sesión y vuelve a entrar.");
 refreshPending=(async()=>{
 try{
 const next=await request("/auth/v1/token?grant_type=refresh_token",{method:"POST",auth:false,body:{refresh_token:previous.refresh_token}});
 if(session!==previous)throw Error("La sesión ha cambiado. Vuelve a iniciar sesión.");
 if(!next?.access_token||!next?.refresh_token)throw Error("No se recibió una sesión válida.");
 session=next;return session;
 }catch(e){throw Error("No se pudo renovar la sesión. Si persiste, cierra sesión y vuelve a entrar. "+e.message)}
 })();
 try{return await refreshPending}finally{refreshPending=null}
}
async function request(path,{method="GET",body,headers={},binary=false,auth=true,retryExpired=true}={}){
 const originalBody=body;
 if(auth&&session)await ensureSession();
 const usedToken=auth?session?.access_token:null;
 const h={apikey:KEY,...headers};
 if(auth&&session)h.Authorization="Bearer "+session.access_token;
 if(body!==undefined&&!(body instanceof Blob)&&!(body instanceof FormData)){h["Content-Type"]="application/json";body=JSON.stringify(body)}
 let r;
 try{r=await fetch(BASE+path,{method,headers:h,body,cache:"no-store"});}
 catch(e){const target=path.startsWith("/storage/")?"almacenamiento de PDF":path.startsWith("/auth/")?"inicio de sesión":"base de datos";const err=new Error("No se pudo conectar con "+target+" ("+method+"). "+(path.includes("/rpc/")?"Operación: "+path.split("/rpc/")[1]+". ":"")+(method==="GET"?"":"No se ha podido confirmar si se guardó el cambio. ")+"Detalle: "+e.message);err.networkFailure=true;throw err;}

 if(!r.ok){let e;try{e=await r.json()}catch{};const message=e?.message||e?.msg||e?.error_description||e?.error||"Error de Supabase";
 if(r.status===401&&auth&&usedToken&&session&&retryExpired&&/jwt expired|token.*expired/i.test(message)){await ensureSession(true,usedToken);if(method==="GET")return request(path,{method,body:originalBody,headers,binary,auth,retryExpired:false});throw Error("La sesión se ha renovado. Revisa el listado y vuelve a realizar la operación.");}
 const err=new Error("HTTP "+r.status+": "+message);err.httpStatus=r.status;err.errorCode=e?.code;throw err;
 }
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
