-- SPDX-License-Identifier: MIT
-- Menu editor layout helpers live in their own module so the WebView can
-- still load local, self-contained HTML without script or network access.
local M = {}
M.css = [[
#mcHdr{gap:8px;flex-wrap:wrap}
#mcLayout{font:inherit;color:inherit;background:#313244;border:1px solid #585b70;border-radius:5px;min-width:0;padding:4px}
#mcLayoutLabel{font-size:12px;margin-left:auto;display:flex;align-items:center;gap:4px;max-width:100%}
#mcDivider{width:12px;flex:0 0 12px;position:relative;cursor:col-resize;touch-action:none;background:#181825}
#mcDivider::after{content:"";position:absolute;top:calc(50% - 18px);left:4px;width:4px;height:36px;background:#7f849c;border-radius:3px}
#mcDivider:hover::after,#mcDivider:focus-visible::after{background:#f5c2e7}
#mcDivider:focus-visible{outline:2px solid #f5c2e7;outline-offset:-2px}
.ci-name{min-width:0;white-space:normal;overflow-wrap:anywhere;line-height:1.35}
.ci-name small{display:block;color:#a6adc8;font-size:10px;margin-bottom:2px}
#mcRightHdr{overflow-wrap:anywhere;max-height:25%;overflow-y:auto}
#mcCatList,#mcPlugList{overscroll-behavior:contain}
@media(max-width:670px){
  #mcFtr{flex-wrap:wrap}
  #mcToast{flex-basis:100%;overflow-wrap:anywhere;max-height:20vh;overflow:auto}
  .ci{padding:5px 2px}
  #mcCatList{padding:5px}
  #mcAddCat,#mcAddPlug{padding:6px 3px}
}
#mcLeft.compact .ci:not(.nocat){display:grid;grid-template-columns:minmax(0,1fr) auto;row-gap:1px}
#mcLeft.compact .ci-name{grid-column:1;grid-row:1}
#mcLeft.compact .ci-cnt{grid-column:2;grid-row:1}
#mcLeft.compact .arrows{grid-column:1;grid-row:2;flex-direction:row}
#mcLeft.compact .arr{min-height:24px;min-width:26px}
#mcLeft.compact .ci-ren{grid-column:2;grid-row:2}
]]
M.script = [[
function folderDepth(c){return c.depth||1;}
function branchEnd(index){
  var cats=state.categories,depth=folderDepth(cats[index]);
  var end=index+1;
  while(end<cats.length&&folderDepth(cats[end])>depth)end++;
  return end;
}
function moveFolder(index,direction){
  var cats=state.categories,depth=folderDepth(cats[index]),end=branchEnd(index);
  var sibling=direction>0?end:index-1;
  while(sibling>=0&&sibling<cats.length&&folderDepth(cats[sibling])>depth)sibling--;
  if(!cats[sibling]||folderDepth(cats[sibling])!==depth)return;
  var branch=cats.slice(index,end);
  var target=direction<0?sibling:branchEnd(sibling)-branch.length;
  var remaining=cats.slice(0,index).concat(cats.slice(end));
  state.categories=remaining.slice(0,target).concat(branch,remaining.slice(target));
  if(sel>=0)sel=state.categories.indexOf(cats[sel]);
  markDirty();render();focusCategory(target);
}
function categoryLabels(){
  var path=[];
  return state.categories.map(function(c){
    path=path.slice(0,folderDepth(c)-1).concat(c.name);
    return {name:path.join(' › '), parent:path.slice(0,-1).join(' › ')};
  });
}

(function(){
  var divider=document.getElementById('mcDivider');
  var body=document.getElementById('mcBody');
  var left=document.getElementById('mcLeft');
  var right=document.getElementById('mcRight');
  var preferred=null,current;
  function bounds(){
    var available=body.clientWidth-divider.offsetWidth;
    var min=Math.min(120,Math.round(available*.4));
    var max=Math.max(min,available-Math.min(220,Math.round(available*.53)));
    return {min:min,max:max,initial:Math.min(210,Math.round(available*.39))};
  }
  function apply(){
    var range=bounds();
    current=Math.max(range.min,Math.min(range.max,preferred===null?range.initial:preferred));
    left.style.width=current+'px';
    left.className=current<192?'compact':'';
    right.className=body.clientWidth-divider.offsetWidth-current<400?'compact':'';
    divider.setAttribute('aria-valuemin',range.min);
    divider.setAttribute('aria-valuemax',range.max);
    divider.setAttribute('aria-valuenow',current);
  }
  function setWidth(value){
    preferred=value;apply();preferred=current;
  }
  divider.addEventListener('keydown',function(e){
    if(e.isComposing||e.altKey||e.metaKey||e.ctrlKey)return;
    var step=e.shiftKey?32:12;
    switch(e.key){
      case 'ArrowLeft':setWidth(current-step);break;
      case 'ArrowRight':setWidth(current+step);break;
      case 'Home':setWidth(bounds().min);break;
      case 'End':setWidth(bounds().max);break;
      case 'Enter':preferred=null;apply();break;
      default:return;
    }
    e.preventDefault();
  });
  divider.addEventListener('dblclick',function(){preferred=null;apply();});
  divider.addEventListener('pointerdown',function(e){
    if(e.button!==0)return;
    e.preventDefault();divider.focus();divider.setPointerCapture(e.pointerId);
  });
  divider.addEventListener('pointermove',function(e){
    if(!divider.hasPointerCapture(e.pointerId))return;
    setWidth(Math.round(e.clientX-body.getBoundingClientRect().left-divider.offsetWidth/2));
  });
  window.addEventListener('resize',apply);
  apply();
})();
]]
return M
