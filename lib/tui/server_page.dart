// Página web del modo servidor (un solo fichero, sin dependencias externas).
const serverPage = r'''<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Herrero · servidor</title>
<style>
:root{--bg:#fff8f3;--fg:#2a1d16;--mut:#6f5f55;--acc:#9a4a12;--card:#fff;--line:#ecd9c8;--ok:#2e7d32;--bad:#c62828;--warn:#ef6c00}
@media (prefers-color-scheme:dark){:root{--bg:#17100c;--fg:#f3e6da;--mut:#b39f90;--acc:#ffb68a;--card:#241a15;--line:#3a2d26}}
*{box-sizing:border-box}body{margin:0;font:15px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;background:var(--bg);color:var(--fg)}
header{background:#1e130e;color:#f0b467;border-bottom:2px solid #e8480c;padding:10px 18px;display:flex;gap:16px;align-items:center;flex-wrap:wrap}
header b{letter-spacing:.06em}header nav{display:flex;gap:6px;margin-left:auto}
header button{background:transparent;color:#fff;border:1px solid #fff4;border-radius:6px;padding:5px 10px;cursor:pointer}
header button.on{background:#fff2}
main{max-width:1150px;margin:0 auto;padding:16px}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 16px;margin-bottom:14px}
textarea,input,select{width:100%;font:inherit;padding:8px;border:1px solid var(--line);border-radius:6px;background:var(--card);color:var(--fg)}
button.p{background:var(--acc);color:#fff;border:0;border-radius:6px;padding:8px 16px;font:inherit;cursor:pointer}
button.s{background:transparent;color:var(--acc);border:1px solid var(--acc);border-radius:6px;padding:6px 12px;font:inherit;cursor:pointer}
button:disabled{opacity:.5;cursor:wait}
.row{display:flex;gap:10px;flex-wrap:wrap;align-items:center}
.mut{color:var(--mut)}.small{font-size:13px}
table{border-collapse:collapse;width:100%;font-size:13.5px}th,td{text-align:left;padding:5px 8px;border-bottom:1px solid var(--line);vertical-align:top}
th{background:#b4642a14}td.n{text-align:right;font-variant-numeric:tabular-nums}
.tabs{display:flex;gap:4px;flex-wrap:wrap;margin-bottom:10px}.tabs button{border:1px solid var(--line);background:var(--card);color:var(--fg);border-radius:6px;padding:5px 10px;cursor:pointer}
.tabs button.on{background:var(--acc);color:#fff;border-color:var(--acc)}
.kpis{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:8px}.kpi{border:1px solid var(--line);border-radius:8px;padding:8px}.kpi b{display:block;font-size:18px}
.src{font-size:12px;padding:1px 6px;border-radius:9px;background:#90a4ae33}
.ok{color:var(--ok)}.bad{color:var(--bad)}.warn{color:var(--warn)}
img.view{max-width:100%;border-radius:8px;border:1px solid var(--line);background:#fff}
.files a{display:inline-block;margin:3px 6px 3px 0;padding:5px 10px;border:1px solid var(--line);border-radius:6px;color:var(--fg);text-decoration:none;font-size:13.5px}
.files a:hover{border-color:var(--acc)}
.hide{display:none}
pre{white-space:pre-wrap;font:13px ui-monospace,Consolas,monospace}
</style>
</head>
<body>
<header><b>HERRERO</b><span class="small">oficina técnica de estructuras metálicas · servidor</span>
<nav><button data-v="calc" class="on">Calcular</button><button data-v="proj">Proyectos</button><button data-v="cat">Catálogo</button><button data-v="info">Estado</button></nav></header>
<main>
<section id="v-calc">
 <div class="card">
  <label for="texto"><b>Describe la estructura</b> como se la contarías a un calderero:</label>
  <textarea id="texto" rows="3" placeholder="marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada"></textarea>
  <div class="row" style="margin-top:8px"><button class="p" id="b-ent">Entender</button>
  <label class="row small" style="width:auto"><input type="checkbox" id="ia" checked style="width:auto"> usar IA</label>
  <span id="st" class="mut small"></span></div>
 </div>
 <div id="ficha" class="card hide"></div>
 <div id="res" class="card hide"></div>
</section>
<section id="v-proj" class="hide"><div class="card"><div class="row"><b>Proyectos guardados</b><button class="s" id="b-proj">Actualizar</button></div><div id="projs"></div></div></section>
<section id="v-cat" class="hide"><div class="card"><input id="q" placeholder="Buscar perfil (HEA 200, UPE, correa Z, 80x40…)"><div id="cat"></div></div></section>
<section id="v-info" class="hide"><div class="card"><pre id="info"></pre></div></section>
<p class="mut small" style="text-align:center">Predimensionado orientativo: debe revisarlo y firmarlo un técnico competente antes de fabricar o montar.</p>
</main>
<script>
const $=s=>document.querySelector(s);
let cur=null, ficha=null, tab=0;
const esc=s=>String(s??'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const n=(v,d=1)=>v==null?'—':Number(v).toLocaleString('es-ES',{minimumFractionDigits:d,maximumFractionDigits:d});
const eur=v=>v==null?'sin precio':Number(v).toLocaleString('es-ES',{style:'currency',currency:'EUR'});
async function api(path,opt={}){
  const k=localStorage.getItem('herrero_clave');
  opt.headers=Object.assign({'Content-Type':'application/json'},k?{'Authorization':'Bearer '+k}:{},opt.headers||{});
  const r=await fetch('/api/'+path,opt);
  if(r.status===401){const c=prompt('Clave del servidor de Herrero:');if(c){localStorage.setItem('herrero_clave',c);document.cookie='herrero_clave='+encodeURIComponent(c)+';path=/;SameSite=Strict';return api(path,opt)}}
  const j=await r.json(); if(!r.ok) throw new Error(j.error||r.statusText); return j;
}
function busy(on,msg){document.querySelectorAll('button.p,button.s').forEach(b=>b.disabled=on);$('#st').textContent=msg||''}
document.querySelectorAll('header nav button').forEach(b=>b.onclick=()=>{document.querySelectorAll('header nav button').forEach(x=>x.classList.toggle('on',x===b));
 for(const v of ['calc','proj','cat','info'])$('#v-'+v).classList.toggle('hide',v!==b.dataset.v);
 if(b.dataset.v==='proj')loadProjects(); if(b.dataset.v==='info')loadInfo(); if(b.dataset.v==='cat')loadCat();});
$('#b-ent').onclick=async()=>{const t=$('#texto').value.trim(); if(!t)return;
 busy(true,'Leyendo la petición'+($('#ia').checked?' con IA…':'…'));
 try{ficha=await api('entender',{method:'POST',body:JSON.stringify({texto:t,ia:$('#ia').checked})});cur=ficha.id;showFicha();$('#res').classList.add('hide')}
 catch(e){alert(e.message)} busy(false)};
function showFicha(){const f=ficha,el=$('#ficha');el.classList.remove('hide');
 const opts=f.tipologias.map(t=>`<option value="${t.id}" ${t.id===f.tipologia?'selected':''}>${esc(t.texto)}</option>`).join('');
 let h=`<b>Lo que he entendido</b> <span class="mut small">«${esc(f.texto)}»</span>`;
 if(f.ia&&f.ia.length)h+=`<div class="mut small">${f.ia.map(esc).join(' · ')}</div>`;
 h+=`<table style="margin-top:8px"><tr><th>Tipología</th><td><select id="f-tipo">${opts}</select></td><td><span class="src">${esc(f.tipologia_origen)}</span>${f.alternativas.length?' <span class="mut small">también podría ser: '+f.alternativas.map(esc).join(', ')+'</span>':''}</td></tr>`;
 for(const r of f.ficha)h+=`<tr><th>${esc(r.etiqueta)}</th><td>${esc(r.valor)}</td><td><span class="src">${esc(r.origen)}</span></td></tr>`;
 h+='</table>';
 if(f.notas.length)h+='<ul class="small mut">'+f.notas.map(x=>'<li>'+esc(x)+'</li>').join('')+'</ul>';
 h+='<details style="margin:8px 0"><summary>Corregir datos de la ficha</summary><div class="kpis" style="margin-top:8px">';
 for(const e of f.editables){const id='c-'+e.campo;
  h+=`<label class="small">${esc(e.etiqueta)}`+(e.tipo==='opcion'?`<select id="${id}"><option value="">(sin cambiar)</option>${e.opciones.map(o=>`<option>${esc(o)}</option>`).join('')}</select>`:`<input id="${id}" ${e.tipo==='numero'?'inputmode="decimal"':''} placeholder="(sin cambiar)">`)+'</label>'}
 h+='</div></details><button class="p" id="b-calc">Calcular</button>';
 el.innerHTML=h; $('#b-calc').onclick=calc;}
async function calc(){const cambios={};for(const e of ficha.editables){const v=$('#c-'+e.campo).value.trim();if(v)cambios[e.campo]=v}
 busy(true,'Calculando…');
 try{const r=await api('calcular',{method:'POST',body:JSON.stringify({id:cur,tipologia:$('#f-tipo').value,cambios})});ficha=r;cur=r.id;showFicha();showRes(r)}
 catch(e){alert(e.message)} busy(false)}
const TABS=['Resumen','Despiece','Soldadura','Isométrica','Render','Comprobaciones','Uniones','Montaje','Corte','Presupuesto','Normativa','Ficheros'];
function showRes(r){window._r=r;const el=$('#res');el.classList.remove('hide');
 el.innerHTML='<div class="tabs">'+TABS.map((t,i)=>`<button data-i="${i}" class="${i===tab?'on':''}">${t}</button>`).join('')+'</div><div id="tab"></div>';
 el.querySelectorAll('.tabs button').forEach(b=>b.onclick=()=>{tab=+b.dataset.i;showRes(window._r)});
 const d=r.resultado,s=d.resumen,f=u=>`${u}${localStorage.getItem('herrero_clave')?'?clave='+encodeURIComponent(localStorage.getItem('herrero_clave')):''}`;let h='';
 switch(TABS[tab]){
 case 'Resumen':h=`<h3>${esc(s.tipologia)} <span class="mut">${esc(s.medidas)}</span></h3><p class="mut">${esc(s.acero)} · ${esc(s.acabado)}${s.cubierta?' · cubierta '+esc(s.cubierta):''}</p>
  <div class="kpis"><div class="kpi">Acero<b>${n(s.acero_kg,0)} kg</b><span class="small mut">${esc(s.ratio)}</span></div><div class="kpi">η máx.<b class="${s.eta_max>1?'bad':'ok'}">${n(s.eta_max,2)}</b></div>
  <div class="kpi">Pintura<b>${n(s.pintura_m2,1)} m²</b></div><div class="kpi">Soldadura<b>${n(s.soldadura_m,1)} m</b></div><div class="kpi">Nieve / viento<b>${n(s.nieve,2)} / ${n(s.viento,2)}</b><span class="small mut">kN/m²</span></div>
  <div class="kpi">Presupuesto (base)<b>${eur(d.presupuesto.base)}</b>${d.presupuesto.sin_precio?`<span class="small warn">${d.presupuesto.sin_precio} sin precio</span>`:''}</div></div>
  ${d.avisos.length?'<ul class="warn">'+d.avisos.map(a=>'<li>'+esc(a)+'</li>').join('')+'</ul>':''}<img class="view" style="margin-top:10px" src="${f(urlOf('render.png'))}" alt="render">`;break;
 case 'Despiece':h=tbl(['Marca','Descripción','Perfil','Long. (mm)','Ud.','Corte','kg'],d.despiece.map(p=>[p.marca,p.descripcion,p.perfil,[n(p.longitud_mm,0)],[p.ud],p.corte,[n(p.kg,1)]]));
  if(d.chapas.length)h+='<h4>Chapas</h4>'+tbl(['Marca','Ud.','Medidas','kg','Descripción'],d.chapas.map(p=>[p.marca,[p.ud],p.medidas,[n(p.kg,1)],p.descripcion]));
  if(d.tornilleria.length)h+='<h4>Tornillería</h4>'+tbl(['Ud.','Descripción','Especificación','Uso'],d.tornilleria.map(t=>[[t.ud],t.descripcion,t.especificacion,t.uso]));break;
 case 'Soldadura':h=`<div class="kpis"><div class="kpi">Cordón total<b>${n(s.soldadura_m,1)} m</b></div><div class="kpi">Consumible (≈65 %)<b>${n(s.consumible_kg,1)} kg</b></div></div>`+
  tbl(['Unión','Tipo','a (mm)','Uniones × long.','Total','Proceso · posición'],d.soldaduras.map(w=>[w.union,w.tipo,[n(w.garganta_mm,0)],`${w.uniones} × ${n(w.longitud_mm,0)} mm`,[n(w.total_m,1)+' m'],w.proceso+' · '+w.posicion+(w.notas?' · '+w.notas:'')]));break;
 case 'Isométrica':h=`<img class="view" src="${f(urlOf('isometrica.svg'))}" alt="isométrica">`;break;
 case 'Render':h=`<img class="view" src="${f(urlOf('render.png'))}" alt="render">`;break;
 case 'Comprobaciones':h=tbl(['','η','Elemento','Comprobación'],d.comprobaciones.map(c=>[c.ok?'✔':'✘',[n(c.eta,2)],c.elemento,c.descripcion+(c.detalle?' — '+c.detalle:'')]));break;
 case 'Uniones':h=tbl(['Marca','Ud.','Medidas','kg','Descripción'],d.chapas.map(p=>[p.marca,[p.ud],p.medidas,[n(p.kg,1)],p.descripcion]))+tbl(['Ud.','Tornillería','',''],d.tornilleria.map(t=>[[t.ud],t.descripcion,t.especificacion,t.uso]));break;
 case 'Montaje':h='<ol>'+d.montaje.map(x=>'<li>'+esc(x)+'</li>').join('')+'</ol>';break;
 case 'Corte':h='<pre>'+esc(d.corte.join('\n'))+'</pre>';break;
 case 'Presupuesto':{const p=d.presupuesto;h=tbl(['Apartado','Concepto','Cantidad','Precio','Total','Nota'],p.lineas.map(l=>[l.apartado,l.concepto,[n(l.cantidad,2)],l.precio==null?'<span class="warn">sin precio</span>':n(l.precio,2)+' '+l.unidad,[eur(l.total)],l.nota]),true)+
  `<p>Coste directo ${eur(p.directo)} · margen ${eur(p.margen)} · <b>base ${eur(p.base)}</b> · IVA ${eur(p.iva)} · <b>total ${eur(p.total)}</b></p>`+(p.sin_precio?`<p class="warn">${p.sin_precio} partidas sin precio: añade precios en la app (Precios) y se usarán aquí.</p>`:'');break}
 case 'Normativa':h=d.normativa.map(x=>`<p><b>${esc(x.codigo)}</b> — ${esc(x.titulo)}<br><span class="mut small">${esc(x.resumen)}</span></p>`).join('');break;
 case 'Ficheros':h='<div class="files">'+r.ficheros.map(x=>`<a href="${f(x.url)}" target="_blank">${esc(x.etiqueta)}</a>`).join('')+'</div>'+
  `<div class="row" style="margin-top:12px"><input id="p-nom" placeholder="Nombre del proyecto" style="max-width:260px" value="${esc(r.proyecto?r.proyecto.nombre:'')}"><input id="p-cli" placeholder="Cliente" style="max-width:200px" value="${esc(r.proyecto?r.proyecto.cliente:'')}"><input id="p-obra" placeholder="Obra" style="max-width:200px" value="${esc(r.proyecto?r.proyecto.obra:'')}"><button class="s" id="b-save">Guardar proyecto</button></div>`;break;}
 $('#tab').innerHTML=h; const bs=$('#b-save'); if(bs)bs.onclick=save;}
function urlOf(name){return window._r.ficheros.find(x=>x.nombre===name).url}
function tbl(head,rows,raw){return '<table><tr>'+head.map(x=>'<th>'+esc(x)+'</th>').join('')+'</tr>'+rows.map(r=>'<tr>'+r.map(c=>Array.isArray(c)?'<td class="n">'+esc(c[0])+'</td>':'<td>'+(raw?c:esc(c))+'</td>').join('')+'</tr>').join('')+'</table>'}
async function save(){try{const r=await api('proyectos',{method:'POST',body:JSON.stringify({id:cur,nombre:$('#p-nom').value,cliente:$('#p-cli').value,obra:$('#p-obra').value})});alert('Proyecto «'+r.nombre+'» guardado')}catch(e){alert(e.message)}}
async function loadProjects(){try{const r=await api('proyectos');$('#projs').innerHTML=r.proyectos.length?tbl(['Nombre','Cliente','Estructura','kg','Presupuesto','Actualizado',''],r.proyectos.map(p=>[p.nombre,p.cliente,p.tipo+' '+p.medidas,[n(p.kg,0)],[p.presupuesto==null?'—':eur(p.presupuesto)],new Date(p.actualizado).toLocaleString('es-ES'),`<button class="s" onclick="openProj('${esc(p.id)}')">Abrir</button>`]),true):'<p class="mut">Sin proyectos guardados.</p>'}catch(e){$('#projs').textContent=e.message}}
async function openProj(id){try{const r=await api('proyectos/'+encodeURIComponent(id));ficha=r;cur=r.id;$('#texto').value=r.texto;document.querySelector('header nav button[data-v=calc]').click();showFicha();tab=0;showRes(r)}catch(e){alert(e.message)}}
let qt;$('#q').oninput=()=>{clearTimeout(qt);qt=setTimeout(loadCat,250)};
async function loadCat(){try{const r=await api('catalogo?q='+encodeURIComponent($('#q').value));$('#cat').innerHTML=r.series.map(s=>`<h4>${esc(s.serie)} <span class="mut small">${s.total} perfiles</span></h4>`+tbl(['Perfil','kg/m','A cm²','Iy cm⁴','Iz cm⁴','Wpl cm³'],s.perfiles.map(p=>[p.nombre,[n(p.kgm,2)],[n(p.area,1)],[n(p.iy,1)],[n(p.iz,1)],[n(p.wpl,1)]]))).join('')||'<p class="mut">Ningún perfil se llama así.</p>'}catch(e){$('#cat').textContent=e.message}}
async function loadInfo(){try{$('#info').textContent=JSON.stringify(await api('estado'),null,2)}catch(e){$('#info').textContent=e.message}}
</script>
</body>
</html>
''';
