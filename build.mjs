import {mkdir,copyFile,cp} from 'node:fs/promises';
await mkdir('dist/vendor/pdfjs',{recursive:true});
for(const f of ['index.html','api.js','pdf-extract.mjs'])await copyFile(f,'dist/'+f);
const root='node_modules/pdfjs-dist/';
for(const f of ['pdf.mjs','pdf.worker.mjs'])await copyFile(root+'legacy/build/'+f,'dist/vendor/pdfjs/'+f);
for(const dir of ['cmaps','standard_fonts','wasm'])await cp(root+dir,'dist/vendor/pdfjs/'+dir,{recursive:true});
await copyFile(root+'LICENSE','dist/vendor/pdfjs/LICENSE');
