# compose_store_screenshots.cjs

[Project history](../README.md) · [Revision b5632fc567b8](../commits-2026-12.md#revision-b5632fc567b8)

Original path `scripts/compose_store_screenshots.cjs`<br>
Source SHA-256 `83e6b57340c8f4a03a99f34714b90a612f9e2b307ec026c96f2d594ff5a255ad`<br>
Historical listing. Original license and attribution apply. See [credits](../../../NOTICE.md).

````javascript
#!/usr/bin/env node
// Usage: node scripts/compose_store_screenshots.cjs --route route.png --planner planner.png
//   --library library.png --output posters [--before previous-posters] [--chromium /path/to/chromium]
// Requires Node.js, Playwright, Chromium and sharp.
// Inputs are untouched, native portrait PNG captures from the product-capture lane.
// The optional "before" directory contains the original route.png, planner.png and pin.png.
const fs = require('node:fs/promises');
const path = require('node:path');
const { parseArgs } = require('node:util');
const { chromium } = require('playwright');
const sharp = require('sharp');

const { values: options } = parseArgs({
  options: Object.fromEntries(['route', 'planner', 'library', 'output', 'before', 'chromium'].map(key => [key, {type:'string'}]))
});
const width = 1320, height = 2868;
const panels = ['route','planner','library'];
const outputFiles = ['01-preview-your-route.png','02-plan-every-stop.png','03-save-your-places.png'];

async function renderGallery(screens) {
  const browser = await chromium.launch({
    executablePath: options.chromium,
    args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader']
  });
  try {
    const page = await browser.newPage({ viewport: {width: width*panels.length, height}, deviceScaleFactor: 1 });
    const template = path.resolve(__dirname,'../website/screenshot-gallery.html');
    const font=await fs.readFile(path.resolve(path.dirname(template),'public/fonts/sora.ttf'));
    const html=(await fs.readFile(template,'utf8')).replace('public/fonts/sora.ttf','data:font/ttf;base64,'+font.toString('base64'));
    await page.setContent(html);
    if (!await page.evaluate(() => window.ribbonReady)) throw new Error('Unable to render the gallery ribbon with WebGL2.');
    await page.evaluate(async sources => {
      for (const [index, panel] of Array.from(document.querySelectorAll('article')).entries()) {
        const device=document.createElement('div');
        device.className='device';
        device.innerHTML='<i class="button sleep"></i><i class="button volume"></i><div class="glass"><img alt=""></div>';
        const img=device.querySelector('img');
        img.src=sources[index];
        panel.append(device);
        await img.decode();
      }
      await document.fonts.ready;
    },screens.map(buffer=>'data:image/png;base64,'+buffer.toString('base64')));
    return await page.screenshot({type:'png', timeout:60000});
  } finally {
    await browser.close();
  }
}

// The validation host paints its diagnostic banner in iOS system yellow at the
// top center. Reject the known compact label shape instead of editing a capture.
async function containsValidationBanner(file, width, height) {
  const boxWidth = Math.floor(width * 0.42);
  const {data, info} = await sharp(file)
    .extract({left: Math.floor((width-boxWidth)/2), top: 0, width: boxWidth, height: Math.ceil(height*0.16)})
    .removeAlpha().toColourspace('srgb').raw().toBuffer({resolveWithObject:true});
  let bannerRows = 0;
  for (let y = 0; y < info.height; y++) {
    let first = boxWidth, last = -1, yellow = 0;
    for (let x = 0; x < boxWidth; x++) {
      const pos = (y*boxWidth+x)*3;
      const r = data[pos], g = data[pos+1], b = data[pos+2];
      if (r >= 252 && g >= 202 && g <= 217 && b <= 12) {
        first = Math.min(first,x);
        last = x;
        yellow++;
      }
    }
    const centered = Math.abs(first+last-boxWidth) < width*.025;
    const span = last-first;
    if (centered && span > width*.21 && span < width*.34 && yellow > span*.34) {
      bannerRows++;
      if (bannerRows >= Math.round(width*.02)) return true;
    } else {
      bannerRows = 0;
    }
  }
  return false;
}

async function run() {
  for (const key of [...panels,'output']) if (!options[key]) throw new Error('Missing --'+key);
  const inputs=await Promise.all(panels.map(async key=>{
    const file=await fs.readFile(options[key]);
    const {width:w,height:h,format}=await sharp(file).metadata();
    if (format!=='png'||w<900||h/w<2.0||h/w>2.3) throw new Error('Expected an original portrait iPhone screenshot for --'+key);
    if (await containsValidationBanner(file,w,h)) throw new Error('Validation banner found on --'+key+'. Capture the native screen again with --guided-capture.');
    return file;
  }));
  const whole=await renderGallery(inputs);
  await fs.mkdir(options.output,{recursive:true});
  const output=file=>path.join(options.output,file);
  await Promise.all(outputFiles.map((file,index)=>sharp(whole).extract({left:width*index,top:0,width,height})
    .removeAlpha().png({compressionLevel:9}).toFile(output(file))));
  await sharp(whole).resize({width:1536}).jpeg({quality:89,mozjpeg:true}).toFile(output('github-screenshot-strip.jpg'));
  if (options.before) {
    const cellWidth=440, cellHeight=956, labelHeight=62, sheetWidth=cellWidth*3;
    const rowGroups=[
      {label:'Before',names:['route.png','planner.png','pin.png'].map(file=>path.join(options.before,file))},
      {label:'After',names:outputFiles.map(output)}
    ];
    const layers=[];
    for (const [row,group] of rowGroups.entries()) {
      const top=row*(cellHeight+labelHeight);
      const heading=Buffer.from('<svg width="'+sheetWidth+'" height="'+labelHeight+'"><text x="20" y="41" fill="#f6f5fa" font-family="sans-serif" font-size="25" font-weight="600">'+group.label+'</text></svg>');
      layers.push({input:heading,left:0,top});
      for (const [column,name] of group.names.entries()) {
        const metadata=await sharp(name).metadata();
        if (metadata.width!==width || metadata.height!==height) throw new Error('Unexpected poster dimensions in '+name);
        const image=await sharp(name).resize(cellWidth,cellHeight).png().toBuffer();
        layers.push({input:image,left:column*cellWidth,top:top+labelHeight});
      }
    }
    await sharp({create:{width:sheetWidth,height:(cellHeight+labelHeight)*2,channels:3,background:'#161518'}})
      .composite(layers).jpeg({quality:92,mozjpeg:true}).toFile(output('screenshots-before-and-after.jpg'));
  }
}
run().catch(error=>{ console.error(error.message);process.exitCode=1; });
````
