(() => {
    const field = id => document.getElementById(id);
    const diagram = field('monitor-diagram');
    const dialog = field('device-dialog');
    let dashboard, selected;
    function el(tag, text, css) {
        const node = document.createElement(tag);
        if (text != null) node.textContent = text;
        if (css) node.className = css;
        return node;
    }
    function mode(value) {
        diagram.hidden = !value;
        field('monitor-table').hidden = value;
        for (const [id, active] of [['table-mode', !value], ['diagram-mode', value]]) {
            field(id).setAttribute('aria-pressed', active);
            field(id).classList.toggle('secondary', !active);
        }
        if (value && dashboard) render();
    }
    field('table-mode').onclick = () => mode(false);
    field('diagram-mode').onclick = () => mode(true);
    function devices() {
        return dashboard.rows.map(row => {
            const issues = dashboard.incidents.filter(x => x.relatedStreetlightId === row.streetlightId);
            const light = {key:'l'+row.streetlightId, title:row.inventoryNumber, row,
                value:row.measurement?.actualBrightness, observation:row.measurement,
                issues:issues.filter(x => x.sensorId == null)};
            light.children = dashboard.sensors.filter(s => s.streetlightId === row.streetlightId).map(s => {
                const lux = s.code === 'ILLUMINANCE';
                const observation = dashboard.live ? (lux ? row.lux : s.code === 'MOTION' ? row.motion : null) :
                    dashboard.sensorHistory.find(x=>x.sensorId===s.sensorId);
                return {key:'s'+s.sensorId, title:lux?'LUX':s.code==='MOTION'?'MOTION':s.code, serial:s.serialNumber, row,
                    observation, value:observation?.value, motion:s.code==='MOTION', issues:issues.filter(x => x.sensorId===s.sensorId)};
            });
            return light;
        });
    }
    function state(d) {
        if (d.issues.some(a => !a.repairRequestedAtUtc)) return ['fault','Аварія'];
        if (d.issues.length) return ['pending','Очікує підтвердження'];
        if (!d.row.isEnabled) return ['unknown','Вимкнено адміністративно'];
        if (d.observation?.isValid===false) return ['unknown','Невалідний показник'];
        if (d.value == null) return ['unknown','Немає даних'];
        return dashboard.live ? ['healthy','Є відгук, активних аварій немає'] : ['unknown','Активних аварій немає'];
    }
    function reading(d) {
        if (d.value==null) return '—';
        if (!d.serial) return d.value+'%';
        if (!d.motion) return Number(d.value).toFixed(2)+' лк';
        return d.observation.isValid ? (d.value===1?'Рух':'Без руху') : String(d.value);
    }
    function block(d) {
        const [color,label] = state(d);
        const button = el('button',null,'device-block');
        button.type='button'; button.dataset.device=d.key;
        button.append(el('strong',d.title),el('span',label,'device-state '+color),el('span',reading(d),'device-value'));
        if (!d.row.isEnabled && d.issues.length) button.append(el('small','Адміністративно вимкнено'));
        if (d.observation?.virtualTimestamp)
            button.append(el('small',d.observation.virtualTimestamp.replace('T',' '),'muted'));
        if (!d.serial) {
            const scale=el('span',null,'device-scale');
            if (d.value!=null) {const fill=el('span'); fill.style.width=d.value+'%';scale.append(fill);}
            button.append(scale);
        }
        button.onclick=()=>{selected=d.key;showDetails(d);if(!dialog.open)dialog.showModal();};
        return button;
    }
    function showDetails(d) {
        const content=field('device-details');
        const timestamp=d.observation?.virtualTimestamp;
        content.replaceChildren(el('h2',d.title+(d.serial?' · '+d.serial:'')),el('p',d.row.inventoryNumber+' · '+d.row.streetName),
            el('p',state(d)[1]),el('p','Адміністративний стан: '+(d.row.isEnabled?'участь дозволено':'участь вимкнено')),
            el('p',(dashboard.live?'Вимір: ':'Історичний вимір: ')+reading(d)+(timestamp?' · '+timestamp.replace('T',' ')+' · #'+d.observation.sessionId:'')));
        if(!d.serial && d.observation?.targetBrightness!=null) content.append(el('p','Задано: '+d.observation.targetBrightness+'%'));
        if (!d.issues.length) content.append(el('p','Активних аварій немає.'));
        for(const issue of d.issues) {
            const link=el('a','№'+issue.incidentId+' · '+issue.incidentTypeName+(issue.repairRequestedAtUtc?' · очікує підтвердження':''));
            link.href='/Incidents/Details/'+issue.incidentId; const item=el('p');item.append(link);content.append(item);
        }
    }
    function render() {
        const focused=document.activeElement?.dataset.device;
        const lights=devices();
        const groups=new Map();
        for(const light of lights) {
            if(!groups.has(light.row.streetName)) groups.set(light.row.streetName,[]);
            groups.get(light.row.streetName).push(light);
        }
        diagram.replaceChildren(el('p','Лінії показують належність пристроїв до вулиці й світильника.','muted'));
        for(const [street, items] of groups) {
            const lane=el('section',null,'street-lane'), grid=el('div',null,'street-blocks');
            lane.append(el('h3',street),grid);
            for(const light of items) {
                const unit=el('div',null,'light-unit'), children=el('div',null,'sensor-blocks');
                unit.append(block(light),children);
                for(const sensor of light.children) children.append(block(sensor));
                grid.append(unit);
            }
            diagram.append(lane);
        }
        if(!lights.length) diagram.append(el('p','Немає обладнання для відображення.','empty'));
        if(focused) Array.from(diagram.querySelectorAll('button')).find(b=>b.dataset.device===focused)?.focus({preventScroll:true});
        if(dialog.open) {
            const device=lights.flatMap(l=>[l,...l.children]).find(d=>d.key===selected);
            if(device&&!field('device-details').contains(document.activeElement))showDetails(device);
        }
    }
    window.updateMonitorDiagram=data=>{ dashboard=data; if(!diagram.hidden)render(); };
})();
