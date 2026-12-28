import * as pdfjs from './vendor/pdfjs/pdf.mjs';
pdfjs.GlobalWorkerOptions.workerSrc=new URL('./vendor/pdfjs/pdf.worker.mjs',import.meta.url).href;
const base=new URL('./vendor/pdfjs/',import.meta.url).href;
export async function extractPdfDraft(blob,progress=()=>{}){
 if(!blob||blob.size>20971520)throw Error('Selecciona un PDF de hasta 20 MB.');
 const data=new Uint8Array(await blob.arrayBuffer());
 const task=pdfjs.getDocument({data,isEvalSupported:false,cMapUrl:base+'cmaps/',cMapPacked:true,standardFontDataUrl:base+'standard_fonts/',wasmUrl:base+'wasm/',useSystemFonts:false,enableXfa:false,stopAtErrors:true});
 try{
 const doc=await task.promise;
 if(doc.numPages>60)throw Error('La extracción está limitada a 60 páginas. Conserva este documento como PDF o importa una plantilla revisada.');
 const sections=[];const missing=[];
 for(let n=1;n<=doc.numPages;n++){
 progress(n,doc.numPages);
 const page=await doc.getPage(n);const content=await page.getTextContent();
 // Preserve the extraction order. Do not infer cells, clinical logic, doses, or section headings.
 const lines=[];let line='';
 for(const item of content.items){if(typeof item.str!=='string')continue;line+=item.str+(item.hasEOL?'':' ');if(item.hasEOL){if(line.trim())lines.push(line.trimEnd());line=''}}
 if(line.trim())lines.push(line.trimEnd());
 const raw=lines.join('\n');
 if(!raw.trim()){missing.push(n);continue}
 if(raw.length>15000)throw Error('Hay una página con demasiado texto para una tarjeta. Importa una plantilla revisada.');
 sections.push({title:'Apartado '+n,page_number:n,content:[{heading:'Texto extraído del PDF — pendiente de organizar',text:raw}]});
 }
 if(missing.length)throw Error('No se pudo extraer texto de todas las páginas ('+missing.join(', ')+'). Puede contener escaneos o imágenes. Usa PDF o una plantilla revisada; no se ha generado un borrador incompleto.');
 if(!sections.length)throw Error('No se encontró texto extraíble.');
 return sections;
 }finally{await task.destroy()}
}
