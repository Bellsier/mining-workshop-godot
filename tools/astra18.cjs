// Original miniature scenery. Run with Node + Playwright (Chrome) from the project root.
const {chromium}=require('playwright'),fs=require('node:fs');
async function paint(){
 // No Canvas drawing is approved to replace an existing slot.
 const files={}, catalog={override:[],sprites:{},places:{}};
 let c,g,W,H,seed=186;
 const rnd=()=> (seed=seed*16807%2147483647)/2147483647;
 const ink='#49332b', oak='#a5683c',gold='#e4b56a',metal='#627577',leaf='#668048',cream='#eadbb8';
 function start(w,h){W=w;H=h;c=document.createElement('canvas');c.width=w*3;c.height=h*3;g=c.getContext('2d');g.scale(3,3);g.lineJoin=g.lineCap='round'}
 function save(id,place=true,scale=2){
  let name=id.replaceAll(':','-')+'.png', a=document.createElement('canvas');a.width=W;a.height=H;
  let d=a.getContext('2d');d.imageSmoothingQuality='high';d.drawImage(c,0,0,W,H);
  let im=d.getImageData(0,0,W,H);
  for(let i=0;i<im.data.length;i+=4){let grain=16*(rnd()-.5);for(let j=0;j<3;j++)im.data[i+j]+=grain}
  d.putImageData(im,0,0);files[name]=a.toDataURL().split(',')[1];
  // Keep these studies in the archive, outside the active catalog even on older loaders.
  if(id==='ore:iron:discovered'||id==='ore:coal:discovered')return;
  if(place)catalog.places[id]={file:name};else catalog.sprites[id]={file:name,texel_scale:scale};
 }
 function finish(color,b=1){if(color){g.fillStyle=color;g.fill()}if(b){g.strokeStyle=ink;g.lineWidth=b;g.stroke()}}
 function box(x,y,w,h,col,b=1,r=1){g.beginPath();g.roundRect(x,y,w,h,r);finish(col,b)}
 function oval(x,y,a,b,col,s=0){g.beginPath();g.ellipse(x,y,a,b,0,0,7);finish(col,s)}
 function poly(p,col,s=1){g.beginPath();for(let i=0;i<p.length;i+=2)g.lineTo(p[i],p[i+1]);g.closePath();finish(col,s)}
 function line(x,y,X,Y,col,b=1){g.beginPath();g.moveTo(x,y);g.lineTo(X,Y);g.lineWidth=b;g.strokeStyle=col;g.stroke()}
 function grad(y,h,a,b){let l=g.createLinearGradient(0,y,0,y+h);l.addColorStop(0,a);l.addColorStop(1,b);return l}
 function plank(x,y,w,h,col=oak){box(x,y,w,h,grad(y,h,col,'#69432e'),1);line(x+1,y+1,x+w-1,y+1,gold,.7);for(let i=0;i<w/7;i++)box(x+1+rnd()*(w-5),y+2+rnd()*(h-3),3,.5,'#50281466',0)}
 function beam(x,y,X,Y,t=4){line(x,y,X,Y,ink,t+2);line(x,y,X,Y,oak,t);line(x-1,y-1,X-1,Y-1,gold,.7)}
 function stone(x,y,r,col='#867e74'){poly([x-r,y,x-r*.78,y-r*.61,x+.23*r,y-r*.89,x+r*.85,y-.46*r,x+r,y,x,y+r*.16],grad(y-r,r,col,'#534b49'),.7);poly([x-r*.74,y-r*.57,x+.22*r,y-r*.87,x+.63*r,y-r*.58,x-.31*r,y-r*.38],'#ffecca55',0)}
 function gem(x,y,a,col){poly([x-a,y-a,x,y-3*a,x+a,y-a*2,x+.7*a,y,x-a*.4,y],grad(y-3*a,3*a,col,'#374450'),.7);poly([x-a,y-a,x,y-3*a,x,y-a*.7],'#fffad987',0)}
 function bush(x,y,r,color=leaf){for(let i=0;i<15;i++){let t=rnd()*6.28,d=rnd()*r;oval(x+Math.cos(t)*d,y+Math.sin(t)*d*.65,r*.42,r*.34,grad(y-r,2*r,'#afbc60',color),.25)}}
 function wheel(x,y,r){oval(x,y,r,r,'#52423a',1);oval(x,y,r*.74,r*.74,metal);for(let a=0;a<6;a++)line(x,y,x+Math.cos(a*1.047)*r,y+Math.sin(a*1.047)*r,ink,1.4);oval(x,y,1.6,1.6,gold)}
 function house(type,stage,roof,lit=true){
  let w=W,h=H,m=w/2,old=type==='museum',snow=type==='frost';
  oval(m,h-6,m-4,5,'#33251862');
  for(let i=0;i<6;i++)box(6+i*(w-12)/6,h-14,(w-12)/6,9,grad(h-14,9,'#baad94','#766454'),.9,2);
  if(stage===0){
   for(let i=0;i<4;i++)for(let j of [10,w-22])box(j+rnd()*4,h-20-i*7,12,7,grad(h-20-i*7,7,'#aeab98','#756e60'));
   beam(9,h-43,m+14,h-12,6);beam(w-13,h-32,m+5,h-9);
   for(let i=0;i<24;i++)stone(10+rnd()*(w-20),h-6-rnd()*15,3+rnd()*7);
   bush(11,h-12,8);bush(w-20,h-7,6);if(old)box(22,h-39,9,23,cream);
   else oval(m,h-20,7,7,metal,2);return
  }
  let e=old?40:snow?49:38;
  if(stage===1){
   for(let x of [10,m,w-10])beam(x,h-12,x,e-12);
   beam(10,e,w-10,e);beam(10,e,m,8);beam(m,8,w-10,e);beam(10,h-13,m,e);
   for(let i=0;i<4;i++)plank(m-8,h-16-i*5,m,5);line(w-22,e,w-22,h-14,gold,2);
   for(let y=e;y<h-16;y+=6)line(w-28,y,w-16,y,cream,2);line(w-28,e,w-28,h-14,gold,2);line(w-16,e,w-16,h-14,gold,2);return
  }
  box(9,e,w-18,h-e-13,grad(e,h-e,old?'#dfcfa4':'#c39868','#866044'));
  for(let y=e+6;y<h-13;y+=5)line(10,y,w-10,y,'#532e2766');
  for(let x of [12,m-11,m+11,w-12]){
   if(old){box(x-4,e,8,h-e-13,grad(e,44,cream,'#b49672'));box(x-6,e,12,6,cream);box(x-6,h-20,12,7,'#ac936c')}
   else beam(x,e,x,h-14,4)
  }
  for(let x of [m*.48,m*1.52]){
   let y=e+10;box(x-7,y,14,16,lit?grad(y,16,'#ffe9a1','#db8737'):'#425051',2);
   line(x,y,x,y+16,ink);line(x-7,y+8,x+7,y+8,ink);plank(x-9,y+16,18,4)
  }
  box(m-9,h-41,18,30,grad(h-41,30,'#392e2e','#795037'),2,4);line(m,h-39,m,h-13,ink);oval(m+4,h-25,1.4,1.4,gold);
  for(let i=0;i<3;i++)box(m-10-i*2,h-13+i*3,20+i*4,3,'#b9a58b');
  if(!old){box(w-24,9,10,23,'#857462');box(w-26,7,14,5,'#b09a7e')}
  for(let i=0;i<6;i++){let a=snow?m-8:old?m-2:21;let l=a-(a-4)*i/6,k=a-(a-4)*(i+1)/6,y=6+i*(e-6)/6;
   poly([l,y,w-l,y,w-k,y+7,k,y+7],grad(y,7,snow?'#f9f1db':roof,snow?'#8ba5aa':'#382e30'),.6);
   for(let j=l+4+i%2*4;j<w-l;j+=10)line(j,y,j-1,y+5,'#3a27334a',.7)}
  plank(4,e,w-8,5);if(old){poly([m-29,e-4,m,14,m+29,e-4],cream,2);gem(m,e-7,5,metal)}
  else{box(m-9,e-14,18,12,ink);oval(m,e-8,4,4,gold);line(m+3,e-5,m+6,e-2,gold,2)}
  bush(9,h-11,6);bush(w-8,h-11,5)
 }
 for(let id of ['appraiser','museum'])for(let i=0;i<3;i++){id==='museum'?start(128,112):start(96,96);house(id,i,id==='museum'?'#547b80':'#687991');save(id+':'+i)}
 for(let id of ['moss','mist','frost','canyon','volcano','starlight'])for(let on of [false,true]){
  start(96,96);let tint={moss:'#6f8542',mist:'#419187',frost:cream,canyon:'#ba5935',volcano:'#64595d',starlight:'#7971a6'}[id];
  if(id==='starlight'){
   box(19,32,58,55,grad(32,55,'#807395','#504357'),2);
   for(let x of [19,31,56,68])box(x,35,9,50,grad(35,50,metal,'#32303d'));
   oval(48,33,33,26,grad(8,51,'#8ea9bb','#414469'),2);
   for(let x of [32,48,64])line(48,9,x,48,gold,1.2);
   plank(11,44,74,6);box(38,56,20,31,on?gold:ink,3,8);plank(11,86,74,6)
  }else if(id==='volcano'||id==='canyon'){
   stone(49,82,45,'#847067');box(34,49,33,36,ink,3,10);
   for(let x of [25,70])beam(x,30,x,85,7);
   for(let y of [27,34,41])plank(13,y,68,7,tint);
   if(id==='canyon'){beam(31,29,51,4);beam(51,4,71,29);wheel(51,22,10);line(51,22,51,65,gold,2)}
   else{box(48,11,15,47,metal);for(let y of [16,24,32])box(42,y,27,4,oak);box(40,61,22,19,on?'#fca846':'#32292a',3,5)}
  }else house(id,2,tint,on);
  if(id==='moss'){bush(24,23,13);bush(13,33,9);wheel(18,76,13)}
  if(id==='mist'){for(let i=0;i<3;i++)plank(5,81+i*5,86,5);beam(72,83,72,48);wheel(72,45,9)}
  if(id==='frost'&&!on){beam(34,86,58,77,9)}
  if(id==='canyon'){for(let i=0;i<4;i++)plank(8+i*6,71+i*5,32,4);beam(12,70,32,94,2);beam(32,70,52,94,2)}
  if(id==='volcano'){for(let x of [12,23]){box(x,9,9,58,grad(9,58,'#a36b46','#363a3a'));for(let y=10;y<67;y+=15)box(x-2,y,13,4,metal)}box(10,67,25,15,on?'#ff9946':'#392f2a',3)}
  if(id==='starlight'){oval(47,18,17,16,grad(2,30,'#9294be','#3d4257'),2);beam(45,17,67,6,6);gem(15,86,8,'#8ee5e0')}
  if(on){line(80,51,80,16,ink,2);poly([81,17,95,20,88,25,94,31,81,30],'#efb95f')}
  save('stop:'+id+(on?'_lit':''),false)
 }
 const people=['merchant','gardener','smith','appraiser_keeper','moss_crafter','mist_engineer','scientist','survivor'];
 people.forEach((id,i)=>{
  start(64,96);let coat=['#a35233','#578055','#644845','#4c586e','#477563','#467789','#c4c8b7','#82634c'][i],hair=['#482b22','#9b532d','#332830','#725045','#432e22','#413338','#bcb9ab','#60463d'][i];
  let scarf=['#e6b556','#e5c690','#cf6735','#5db3a5','#afc45e','#ec9958','#648bad','#d3b08a'][i];
  oval(32,92,17,3,'#31252260');
  for(let s of [-1,1]){let x=32+s*6;poly([x-6,48,x+6,48,x+4,84,x-3,84],grad(48,35,'#514941','#302b2c'));box(x-4,75,8,16,'#563a2d');box(x-4+(s<0?-3:0),88,11,5,'#382b27');line(x-4,78,x+4,78,oak)}
  if(i===7||i===0)box(12,21,27,30,oak,2,5);
  let hem=[58,63,51,66,60,52,65,57][i];
  poly([25,18,38,18,45,23,41,40,46,hem,19,hem,23,39,19,23],grad(18,hem-16,coat,'#3c3333'),1.3);
  poly([24,24,38,24,39,40,43,hem-3,26,hem-3,29,42],coat,.4);
  if([1,2,4].includes(i))poly([26,25,37,25,43,56,21,56],grad(25,31,i===2?oak:cream,'#765039'));
  line(21,40,42,41,ink,4);box(30,39,5,4,gold);line(24,21,40,42,'#805235',3);
  for(let s of [-1,1]){let x=32+11*s;line(x,25,x+s*3,46,ink,9);line(x,25,x+s*3,46,coat,7);line(x-2,24,x+s*3-2,42,'#ffe4bd70',1.5);oval(x+s*3,49,3.5,4,'#c3835a',1)}
  g.save();g.translate(32,18);g.scale(.82,.77);g.translate(-32,-18);
  oval(32,11,6.8,8,grad(4,16,'#fed9ab','#bb7650'),1);
  oval(32,6,7.5,4.6,hair,.8);poly([25,5,26,14,30,8,36,6,39,12,39,5],hair,0);
  for(let x of [29.5,34.5])oval(x,12,.8,1,ink);
  g.restore();
  poly([23,17,33,20,41,16,40,22,30,26,23,22],scarf,.8);
  if(i===0){box(25,5,14,6,'#98472c',1,3);box(37,41,15,16,oak,1,3);box(38,44,13,6,'#cf9658');oval(44,50,2,2,gold)}
  if(i===1){oval(32,7,14,3,gold,1);box(25,1,14,6,gold,1,3);box(39,49,15,12,metal);poly([54,54,63,46,55,59],metal);oval(47,47,5,4,null,1.7)}
  if(i===2){box(22,5,20,3,scarf);beam(46,57,52,32,2);box(45,30,15,8,metal,2)}
  if(i===3){oval(32,5,10,4,coat,1);line(46,51,53,37,gold,3);oval(54,34,6,6,'#99cec7',2);oval(52,32,2,1,cream)}
  if(i===4){bush(24,7,5);beam(44,54,55,32,2);for(let j=0;j<4;j++)oval(54-j,31+j*3,6,2,leaf,1)}
  if(i===5){for(let x of [28,36])oval(x,7,3.5,3,metal,1.4);line(44,56,54,33,metal,4);poly([50,36,48,29,52,32,57,30,58,26,60,33,55,37],metal)}
  if(i===6){for(let x of [29.5,34.5])oval(x,13.4,2.2,1.9,null,.8);box(39,40,14,18,'#3c5460');oval(46,46,4,4,'#95dcd7');line(46,46,49,44,ink)}
  if(i===7){line(19,23,42,47,cream,4);line(19,47,34,43,cream,6);beam(48,36,52,92,2);box(22,6,20,3,cream)}
  save('npc:'+id,false,4)
 });
 start(48,56);for(let x of [7,40])beam(x,15,x,53);for(let y=10;y<39;y+=7)plank(3,y,42,7);poly([1,12,10,4,38,4,47,12],'#7f4934');box(9,16,13,17,cream);box(24,19,14,18,gold);oval(32,28,3,3,'#ab432b');save('board');
 start(320,216);for(let i=0;i<1300;i++){let x=9+rnd()*302,y=10+rnd()*196;oval(x,y,rnd()*9,4,'#73814454')}
 for(let i=0;i<4;i++)for(let j=0;j<3;j++){let x=14+i*75,y=14+j*65;box(x,y,66,55,'#66552e68',0,15);for(let k=0;k<6;k++)line(x+6,y+7+k*8,x+58,y+7+k*8,'#d1b27350',2)}
 for(let i=0;i<62;i++){let x=9+rnd()*302,y=i%2?9:206;bush(x,y,5);oval(x,y,2,2,i%3?cream:'#e38c52')}save('garden');
 start(616,532);
 for(let y=90;y<512;y+=22)for(let x=-((y/22|0)%2)*64;x<616;x+=128){
  plank(x,y,128,22,['#b78154','#ad774c','#b67e4d'][rnd()*3|0]);
  for(let j=0;j<9;j++){let xx=x+6+rnd()*70,yy=y+3+rnd()*16;line(xx,yy,xx+7+rnd()*39,yy+rnd()*1.3,'#f3d8a633',.8)}
  if(rnd()<.25)oval(x+64,y+10,7,1.6,'#633f3277')
 }
 let pool=g.createRadialGradient(308,294,90,308,294,350);pool.addColorStop(0,'#ffbf6c17');pool.addColorStop(1,'#21191c96');box(0,90,616,422,pool,0);
 for(let y=0;y<96;y+=16)plank(0,y,616,16,'#915435');
 for(let x of [0,596])plank(x,0,20,532);for(let x of [0,347])plank(x,512,269,20);
 for(let x of [95,431]){box(x,10,90,66,'#412a22',3);for(let i=0;i<4;i++)box(x+5+20*i,15,18,55,grad(15,55,'#71979a','#f8d696'));plank(x-8,72,106,9)}
 for(let x of [32,218,378,564])plank(x,1,17,93);save('room');
 start(192,96);box(3,3,186,90,'#874232',2,8);box(9,9,174,78,'#366566',3,5);for(let x of [42,96,150]){poly([x,14,x+27,48,x,82,x-27,48],gold);poly([x,23,x+19,48,x,73,x-19,48],'#9c5034');gem(x,61,8,cream)}save('rug');
 start(104,176);plank(2,2,100,172);box(8,18,88,144,cream,2,9);box(17,22,70,30,grad(22,30,'#fff6d5','#b69872'),1,8);box(7,58,90,104,grad(58,104,'#75a09b','#284d52'),1,5);for(let y of [66,72,143,149])line(9,y,94,y,gold,2);plank(2,157,100,15);save('bed');
 start(128,112);box(2,3,124,105,'#513126');for(let y of [33,65,97]){for(let x=8;x<115;x+=9){let h=11+rnd()*17;box(x,y-h,8,h,[leaf,metal,oak,'#954532'][rnd()*4|0]);line(x+1,y-5,x+7,y-5,gold)}plank(1,y,126,7)}save('shelf');
 for(let [id,w,h] of [['table',96,64],['stool',32,36],['decor:bench',56,36]]){start(w,h);for(let x of [6,w-9])beam(x,9,x,h-4);for(let j=0;j<4;j++)plank(1,2+j*h*.16,w-2,h*.16);if(id==='table'){box(15,12,28,23,cream);oval(73,21,9,8,metal,1);oval(73,19,7,6,ink)}save(id)}
 start(72,104);box(23,0,24,44,metal,2);for(let y of [8,29])box(19,y,32,5,'#424448');box(7,37,58,64,grad(37,65,metal,'#343536'),2,5);box(16,53,40,33,'#3a2323',3,7);for(let x=21;x<53;x+=6)gem(x,82,5+rnd()*4,'#ffac33');box(3,35,66,8,'#424142');save('stove');
 start(72,56);plank(3,6,66,48);plank(2,5,68,24);for(let x of [10,55])box(x,6,6,47,metal);box(29,21,14,14,gold);save('chest');
 for(let [id,w,h] of [['plant',40,60],['decor:flowerPot',32,40],['decor:shrub',40,40]]){start(w,h);poly([5,h-21,w-5,h-21,w-9,h-2,9,h-2],oak);box(3,h-23,w-6,6,'#ae613b');for(let j=0;j<6;j++)bush(w/2+Math.sin(j)*7,11+rnd()*(h-30),8);if(id.endsWith('Pot'))for(let x of [9,17,23])oval(x,12+rnd()*4,3,3,cream);save(id)}
 for(let [id,w,h] of [['torch',24,48],['decor:lantern',28,44]]){start(w,h);beam(w/2,17,w/2,h-3);box(5,10,w-10,14,gold);gem(w/2,21,6,'#ffbc33');save(id)}
 for(let [id,w,h] of [['oreStatue',36,56],['crystalFountain',60,60],['goldenPick',40,60]]){start(w,h);stone(w/2,h-6,w*.46);if(id==='goldenPick'){beam(10,40,30,12);line(18,6,37,20,gold,6)}else{gem(w/2,h-17,12,id==='oreStatue'?metal:'#8bfbfc');if(w===60)oval(30,45,24,5,'#84bdcb')}save('decor:'+id)}
 for(let id of ['undiscovered','mana:secured','mana:discovered','rareMetal:secured','rareMetal:discovered','iron:discovered','coal:discovered']){
  start(48,40);stone(23,33,19);stone(11,35,9);stone(37,34,9);
  if(id==='undiscovered')bush(13,24,6);else{for(let x of [16,23,29])gem(x,30,3+rnd()*2,({mana:'#bf85ee',rareMetal:'#daf0f2',iron:'#da8963',coal:'#363841'})[id.split(':')[0]]);if(id.endsWith('secured')){line(36,26,36,3,ink,2);poly([36,3,47,6,36,11],gold)}}
  save('ore:'+id,false)
 }
 start(60,52);stone(30,44,29);box(12,12,36,37,'#292527',1,9);for(let x of [10,50])beam(x,12,x,46,6);beam(5,10,55,10,7);for(let x of [20,40])line(30+(x-30)*.45,33,x,51,metal,3);save('prop:oldShaftEntrance',false);
 start(32,44);for(let x of [5,27])beam(x,7,x,41);beam(2,5,30,5);beam(5,16,15,6,2);save('prop:timberSupport',false);
 start(40,32);for(let x of [10,29])wheel(x,26,5);stone(20,13,13);poly([1,9,39,9,34,23,6,23],metal);plank(2,9,36,4);save('prop:mineCart',false);
 for(let [id,w,h] of [['exposedVein',32,24],['crystal',28,36],['diggingMarks',32,20],['clearing',68,32]]){start(w,h);if(h>20&&w<50){stone(w/2,h-3,12);gem(w/2,h-7,h/4,id==='crystal'?'#9eeefa':'#d58952')}else for(let j=0;j<15;j++)oval(6+rnd()*(w-12),3+rnd()*(h-6),4,1,'#75462e66');save('prop:'+id,false)}
 return {files,catalog}
}
(async()=>{const b=await chromium.launch({channel:'chrome'});try{
 const p=await b.newPage();const {files,catalog}=await p.evaluate(paint);
 const dir='art/lab/astra18/';fs.mkdirSync(dir,{recursive:true});
 for(const [name,data] of Object.entries(files))fs.writeFileSync(dir+name,Buffer.from(data,'base64'));
 fs.writeFileSync(dir+'catalog.json',JSON.stringify(catalog,null,2)+'\n');console.log(Object.keys(files).length);
}finally{await b.close()}})()
