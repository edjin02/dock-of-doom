const fs = require("fs"), vm = require("vm"), assert = require("assert");
const code = fs.readFileSync(__dirname+"/Herdr/mods/mochi-pane/main.js","utf8")
  .replace(/^import .*$/gm,"").replace("export default class","class");
const panes = ["left","right","blocked","other"].map((pane,i)=>({
  pane,terminal:"t"+i,tab:i===3?"b":"a",status:i===2?"blocked":"working",title:"private"
}));
let statusRow = 10, label = "• Working (esc to interrupt)";
let files = {}, pane = "left", task, visible = true;
const mock = {View:class{}, checking:()=>false, home:()=>"", focused:()=>({tab:"a"}),
  panes:()=>panes,props:()=>({pane}), agents:()=>panes.map(p=>({...p,since:500})),
  settings:()=>({zoom:1}),window:{bounds:()=>({x:40,y:25}),viewport_size:()=>({width:1200,height:840})},
  terminalRows:(id,from,count)=>{
    assert.equal(id,"t1");
    if(!count)return {total:40};
    assert.equal(from,24);assert.equal(count,16);
    return {rows:Array.from({length:16},(_,i)=>({cells:Array.from(i===statusRow?label:"private",text=>({text}))}))};
  },
  win:()=>({visible}), readTextFile:async path=>files[path.split("/").pop()]??null,
  writeTextFile:async(path,data)=>files[path.split("/").pop()]=data};
const Header=vm.runInNewContext(code+"\nTerminalsPane",mock);
const cx={timer:{every(){}},notify(){},spawn:fn=>task=fn(cx)};
const h=new Header(); h.init({},cx);
async function tick(){h.sent=0;h.poll(cx);await task}
(async()=>{
  await tick();
  const jobs=()=>JSON.parse(files["active.json"]).jobs;
  assert.deepStrictEqual(jobs().map(j=>j.pane),["left","right"]);
  assert(!files["active.json"].includes("private"));
  files["visit.json"]=JSON.stringify({...jobs()[1],start:1,end:Date.now()+5000,style:3});
  await tick();assert(!files["aim.json"]);
  pane="right";await tick();
  const aim=()=>JSON.parse(files["aim.json"]);
  assert(aim().matched && aim().x>425 && aim().x<840);
  const firstY=aim().y;
  mock.settings=()=>({zoom:1,terminal_padding:[10,6]});
  await tick();
  assert(aim().matched && aim().x===6+(1200-12-16)/3+8+10+2.5*9);
  assert.equal(aim().y,834-6-5.5*19);
  label=" ⠋ Agent"+" ".repeat(44)+"esc  interrupt";
  await tick();
  assert(aim().matched && aim().x<460 && aim().y===firstY);
  label="• Working (esc to interrupt)";
  const original=files["visit.json"];
  files["visit.json"]=JSON.stringify({...jobs()[0],scouts:[jobs()[1]],start:2,end:Date.now()+5000});
  await tick();
  const scout=JSON.parse(files["scout-0.json"]);
  assert(scout.matched && scout.start===2 && scout.y===firstY && aim().start===1);
  assert.deepStrictEqual(Object.keys(scout).sort(),["matched","start","time","x","y"]);
  delete files["scout-0.json"];
  panes[0].zoomed=true;await tick();assert(!files["scout-0.json"]);
  panes[0].zoomed=false;
  files["visit.json"]=original;
  statusRow=12;label="Waiting for AI";panes[1].zoomed=true;await tick();
  assert(aim().matched && aim().x<100 && aim().y===firstY+38);
  assert.equal(jobs().length,1);
  label="private";await tick();assert(!aim().matched);
  assert(!JSON.stringify(files).includes("private"));
  delete files["aim.json"];
  visible=false;await tick();assert(!files["aim.json"]);
  visible=true;panes[1].status="done";await tick();assert(!files["aim.json"]);
  panes[1].status="working";panes[1].zoomed=false;
  const pair=[panes[1],panes[0]];
  h.size={width:1188};h.box={x:6,y:52,width:1188};
  mock.window.sessionStorage={getItem:()=>JSON.stringify({x:6,y:600,width:1188})};
  mock.settings=()=>({zoom:1,terminal_padding:0,terminal_cell_width:1.5});
  statusRow=15;label="界 Working";
  const rows=mock.terminalRows;
  mock.terminalRows=(...args)=>{
    const result=rows(...args);
    if(result.rows)result.rows[15].cells[0].wide=true;
    return result;
  };
  const top=h.aim(pair[0],pair);
  assert(top.matched && top.y===600-8-9.5 && top.x===6+3.5*9*1.5);
  h.box={x:6,y:600,width:1188};
  assert.equal(h.aim(pair[0],pair.reverse()).y,834-9.5);
  statusRow=0;assert(!h.aim(panes[1],pair).matched);
  console.log("Mocked status, split, stacked, zoom, visibility and privacy checks passed");
})().catch(e=>{console.error(e);process.exitCode=1});
