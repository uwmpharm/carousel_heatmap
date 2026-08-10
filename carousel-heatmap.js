const SUPABASE_URL = 'https://iynuqsbgnshlromwkzfl.supabase.co';
const SUPABASE_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Iml5bnVxc2JnbnNobHJvbXdremZsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzU1MDQ5NzcsImV4cCI6MjA5MTA4MDk3N30.SGvfrCXQbgbZk_ptt97R3sYGetFdB6KfRmJvoF1LpGI';
const sb = supabase.createClient(SUPABASE_URL, SUPABASE_KEY);


function toggleCellHighlight(el) { el.classList.toggle('clicked-highlight'); }

// Smart Copy Logic: Distinguishes between Item # and Location Name
function smartCopy(value, type, drugName = "") {
    if (!value) return;
    navigator.clipboard.writeText(value).then(() => {
        const toast = document.getElementById("toast");
        if (type === 'location') {
            toast.innerHTML = `Copied Location: <b>${value}</b>`;
        } else {
            toast.innerHTML = `Copied Item #: <b>${value}</b><br><small>${drugName}</small>`;
        }
        toast.className = "show";
        setTimeout(() => { toast.className = toast.className.replace("show", ""); }, 3000);
    });
}

function setupCrosshair() {
    const heatmapDiv = document.getElementById('output');
    heatmapDiv.addEventListener('mouseover', e => {
        const cell = e.target.closest('td, th');
        if (!cell) return;
        const table = cell.closest('table');
        const row = cell.parentElement;
        let absCol = cell.cellIndex;
        if (row.parentElement.tagName === 'THEAD' && row.rowIndex === 1) absCol += 1; 
        if (absCol === 0) return;
        const rows = table.rows;
        const binIdx = Math.ceil(absCol / 5);
        if (rows[0].cells[binIdx]) rows[0].cells[binIdx].classList.add('col-highlight');
        if (rows[1].cells[absCol - 1]) rows[1].cells[absCol - 1].classList.add('col-highlight');
        const bodyRows = table.querySelector('tbody').rows;
        for (let r of bodyRows) if (r.cells[absCol]) r.cells[absCol].classList.add('col-highlight');
    });
    heatmapDiv.addEventListener('mouseout', e => {
        document.querySelectorAll('.col-highlight').forEach(el => el.classList.remove('col-highlight'));
    });
}

function runSearch() {
    const query = document.getElementById('searchInput').value.toLowerCase().trim();
    const resultsLabel = document.getElementById('searchResultLoc');
    const allCells = document.querySelectorAll('td');
    let firstMatch = null;
    let count = 0;
    allCells.forEach(td => {
        td.classList.remove('search-match');
        const searchTag = td.getAttribute('data-search');
        if (query && searchTag && searchTag.includes(query)) {
            td.classList.add('search-match');
            if (!firstMatch) firstMatch = td;
            count++;
        }
    });
    if (firstMatch) {
        firstMatch.scrollIntoView({ behavior: 'smooth', block: 'center', inline: 'center' });
        resultsLabel.innerHTML = `Matches: ${count}`;
    } else {
        resultsLabel.innerHTML = query ? "Not found" : "";
    }
}
//window.runSearch = runSearch;
document.addEventListener('DOMContentLoaded', () => {
    const searchBtn = document.getElementById('btn-search');
    if (searchBtn) {
        searchBtn.addEventListener('click', runSearch);
    }
});

function generateMap(masterInfo, locPicks, itemStats, maxP){
    const status = document.getElementById('status-msg');

    let html = "";
        for(let unit of ['1', '2']) {
            html += `<h2>Carousel ${unit}</h2><div class="heatmap-container"><table><thead>`;
            html += `<tr><th class="shelf-lbl" rowspan="2">Shelf</th>`;
            for(let b=1; b<=16; b++) {
                let ergo = (b >= 3 && b <= 12) ? "ergo-zone" : "";
                html += `<th colspan="5" class="${ergo} ${b<16?'bin-divider':''}">Bin ${b}</th>`;
            }
            html += `</tr><tr>`;
            for(let b=1; b<=16; b++) {
                for(let s of ['A','B','C','D','E']) {
                    html += `<th class="${s==='E'&&b<16?'bin-divider':''}" style="font-size:8px; color:#888;">${s}</th>`;
                }
            }
            html += `</tr></thead><tbody>`;

            for(let shelf=23; shelf>=1; shelf--) {
                html += `<tr><td class="shelf-lbl">${shelf}</td>`;
                for(let b=1; b<=16; b++) {
                    for(let s of ['A','B','C','D','E']) {
                        let loc = `MC${unit}.${shelf.toString().padStart(2, '0')}.${b.toString().padStart(2, '0')}${s}`;
                        let picks = locPicks[loc] || 0;
                        let master = masterInfo[loc];
                        let stats = (master && master.isActualItem) ? itemStats[master.id] : null;
                                
                        let bgColor = "";
                        let textColor = "#333";
                        let cellClass = "";
                        let cellContent = "";

                        if (master && master.statusVal === 'NU') {
                            if (master.isActualItem) {
                                cellClass = "status-error";
                                cellContent = "ERR";
                            } else {
                                cellClass = "status-nu";
                            }
                        } else if (!master || !master.isActualItem) {
                            cellClass = "status-open";
                        } else {
                            if (picks > 0) {
                                let ratio = picks / maxP;
                                bgColor = `rgb(255, ${Math.floor(255-(255*ratio))}, ${Math.floor(180-(180*ratio))})`;
                                if(ratio > 0.5) textColor = "white";
                                cellContent = picks;
                            } else {
                                cellClass = "status-assigned-idle";
                                cellContent = "0";
                            }
                        }

                        let searchTag = (master && master.isActualItem) ? `${master.id} ${master.name}`.toLowerCase() : "";
                        let tooltip = `Location: ${loc}\n`;
                        tooltip += (master && master.isActualItem) ? `Item # ${master.id}\n${master.name}\nPicks: ${picks}` : "Open Location";
                        if (master && master.widthVal) tooltip += `\nWidth: ${master.widthVal}`;
                        if (stats) tooltip += `\n---\nMethod: ${stats.method}\nDemand: ${stats.demand}\nMax Stock: ${stats.max}`;

                        // Logic for Copy Action: Copy Location if Open, Copy Item # if Assigned
                        let valToCopy = (master && master.isActualItem) ? master.id : loc;
                        let copyType = (master && master.isActualItem) ? 'item' : 'location';
                        let drugName = (master && master.isActualItem) ? master.name.replace(/'/g, "\\'") : "";
                                
                        let clickAction = `onclick="smartCopy('${valToCopy}','${copyType}','${drugName}'); toggleCellHighlight(this);"`;
                        let border = (s === 'E' && b < 16) ? "bin-divider" : "";
                                
                        html += `<td class="${border} ${cellClass}" 
                                    style="${bgColor ? 'background-color:'+bgColor+';' : ''} color:${textColor};" 
                                    title="${tooltip}" data-search="${searchTag}" data-loc="${loc}" 
                                    ${clickAction}>${cellContent}</td>`;
                    }
                }
                html += `</tr>`;
            }
            html += `</tbody></table></div>`;
        }
        document.getElementById('output').innerHTML = html;
        status.innerHTML = "Success";
        setupCrosshair();

        // ---- Load Balancer ----
        let c1Total = 0, c2Total = 0;
        Object.entries(locPicks).forEach(([loc, cnt]) => {
            if (loc.startsWith('MC1.')) c1Total += cnt;
            else if (loc.startsWith('MC2.')) c2Total += cnt;
        });
        const grandTotal = c1Total + c2Total;
        if (grandTotal > 0) {
            const p1 = c1Total / grandTotal;
            const p2 = c2Total / grandTotal;
            const pct1 = Math.round(p1 * 100);
            const pct2 = Math.round(p2 * 100);
            const diff = Math.abs(pct1 - pct2);
            const busier = c1Total > c2Total ? 1 : (c2Total > c1Total ? 2 : 0);

            document.getElementById('lb-picks-1').textContent = c1Total.toLocaleString();
            document.getElementById('lb-pct-1').textContent = `Carousel 1 — ${pct1}%`;
            document.getElementById('lb-picks-2').textContent = c2Total.toLocaleString();
            document.getElementById('lb-pct-2').textContent = `Carousel 2 — ${pct2}%`;

            document.getElementById('lb-bar-1').style.width = pct1 + '%';
            document.getElementById('lb-bar-2').style.width = pct2 + '%';
            document.getElementById('lb-bar-label-1').textContent = pct1 >= 15 ? pct1 + '%' : '';
            document.getElementById('lb-bar-label-2').textContent = pct2 >= 15 ? pct2 + '%' : '';

            const tag = document.getElementById('lb-status-tag');
            const deltaLbl = document.getElementById('lb-delta-label');
            if (diff <= 5) {
                tag.textContent = '✓ Balanced'; tag.className = 'lb-balance-tag lb-balanced';
            } else if (diff <= 20) {
                tag.textContent = `C${busier} +${diff}% heavier`; tag.className = 'lb-balance-tag lb-skewed';
            } else {
                tag.textContent = `C${busier} overloaded`; tag.className = 'lb-balance-tag lb-heavy';
            }
            deltaLbl.textContent = `Δ ${Math.abs(c1Total - c2Total).toLocaleString()} picks`;
            document.getElementById('loadBalancer').style.display = 'flex';
        }
}

async function fetchFromSb() {
    const status = document.getElementById('status-msg');
    status.innerHTML = "Processing...";

    try{
        const {data: lcfData, error: lcfErr} = await sb.from('wms_lc_f').select('location, forward_pick_item, description_1, location_status, width');
        if (lcfErr) throw lcfErr;

        const {data: itfData, error: itfErr} = await sb.from('wms_it_f').select('item').eq('task', 'RPCK');
        if(itfErr) throw itfErr;

        const {data: itemData, error: itemErr} = await sb.from('dms_item_w').select('item, replenishment_method_description, demand_last_61_90, maximum_quantity_to_stock');//not sure about max
        if(itemErr) throw itemErr;

        const masterInfo = {};
        const itemToLocs = {};
        lcfData.forEach(row => {
            const loc = String(row.location || "").trim();
            const id = String(row.forward_pick_item || "").trim();
            const name = String(row.description_1 || "").trim();
            const statusVal = String(row.location_status || "").trim();
            const widthVal = String(row.width || "").trim();
            const isActualItem = id && id.toUpperCase() != 'OPEN';

            masterInfo[loc] = {id, name, statusVal, widthVal, isActualItem};
            if(isActualItem){
                if(!itemToLocs[id]){
                    itemToLocs[id] = [];
                }
                itemToLocs[id].push(loc);
            }
        });

        const locPicks = {};
        let maxP = 1;
        itfData.forEach(line => {
            const id = line.trim();
            if(id && itemToLocs[id]) {
                itemToLocs[id].forEach(loc => {
                    locPicks[loc] = (locPicks[loc] || 0) + 1;
                    if(locPicks[loc] > maxP) maxP = locPicks[loc];
                });
            }
        });

        const itemStats = {};
        itemData.forEach(row => {
            itemStats[row.item] = {method: row.replenishment_method, demand: row.demand_last_61_90, max: row.maximum_quantity_to_stock};


        });

        generateMap(masterInfo, locPicks, itemStats, maxP);
        status.innerHTML = "Loaded from Supabase."

    } catch(err){
        status.innerHTML = "Error:" + err.message;
    }
}


document.addEventListener('DOMContentLoaded', () => {
    const connectBtn = document.getElementById('btn-connect');
    if (connectBtn) {
        connectBtn.addEventListener('click', fetchFromSb);
    }
});


function processData() {
    const status = document.getElementById('status-msg');
    status.innerHTML = "Processing...";
    try {
        const masterText = document.getElementById('masterData').value.trim();
        const pickText = document.getElementById('pickData').value.trim();
        const statsText = document.getElementById('statsData').value.trim();
                
        const itemStats = {};
        statsText.split('\n').forEach(line => {
            const p = line.split('\t');
            if(p.length >= 4) itemStats[p[0].trim()] = { method: p[1], demand: p[2], max: p[3] };
        });

        const masterInfo = {};
        const itemToLocs = {};
        masterText.split('\n').forEach(line => {
            const p = line.split('\t');
            if(p.length >= 1) {
                const loc = p[0].trim();
                let id = (p[1] || "").trim();
                const name = (p[2] || "").trim().replace(/["']/g, "");
                const statusVal = (p[3] || "").trim().toUpperCase();
                const widthVal = (p[4] || "").trim();
                const isActualItem = id && id.toUpperCase() !== 'OPEN';
                masterInfo[loc] = { id, name, statusVal, widthVal, isActualItem };
                if(isActualItem) {
                    if(!itemToLocs[id]) itemToLocs[id] = [];
                    itemToLocs[id].push(loc);
                }
            }
        });

        const locPicks = {};
        let maxP = 1;
        pickText.split('\n').forEach(line => {
            const id = line.trim();
            if(id && itemToLocs[id]) {
                itemToLocs[id].forEach(loc => {
                    locPicks[loc] = (locPicks[loc] || 0) + 1;
                    if(locPicks[loc] > maxP) maxP = locPicks[loc];
                });
            }
        });

        generateMap(masterInfo, locPicks, itemStats, maxP);
        status.innerHTML = "Success"
    } catch (err) {
        status.innerHTML = "Error: " + err.message;
    }
}

document.addEventListener('DOMContentLoaded', () => {
    const processBtn = document.getElementById('btn-update');
    if(processBtn){
        processBtn.addEventListener('click', processData);
    }
});