// Qué muestra el notch: datos inventados, estados y secciones. GPL-3.0.
//
// Es la única fuente del notch dibujado de la web. Recrea el de Kinti 1.3: cerrado, una
// línea de luz en el borde; abierto, una sola cosa por sección y los botones debajo.
// Las medidas y el aspecto están en notch.css; lo que pasa al tocarlo, en demo.js.
//
// En el HTML basta con un elemento vacío:
//   <div class="notch" data-cerrado="espera"></div>        un estado cerrado, con su luz
//   <div class="notch" data-panel-fijo="agentes"></div>    una sección abierta, sin interacción
window.KintiNotch = (() => {
  const icono = (n, c = '') => `<svg class="icono ${c}" aria-hidden="true"><use href="#i-${n}"/></svg>`;

  // ---- Estados del notch cerrado, de más a menos urgente
  // opcion: nombre en el selector. lee: para lectores de pantalla. lados: qué va a cada
  // lado. luz: "late", "corre" o un avance de 0 a 1. panel: qué se abre. texto: leyenda.

  const escenas = {
    espera: { opcion: 'Te espera', panel: 'agentes', color: 'naranja', luz: 'late', lados: [icono('destellos'), '<b>1</b>'], lee: 'un agente te espera', texto: 'El borde late en naranja. Abres el notch y ves quién te espera.' },
    permiso: { opcion: 'Pide permiso', panel: 'permiso', color: 'naranja', luz: 'late', lados: [icono('destellos'), '<b>1</b>'], lee: 'Claude pide permiso en tienda-web', texto: 'Pruébalo: responde desde el notch. Si pasan 45 segundos, Claude Code te pregunta en la terminal.' },
    reunion: { opcion: 'Reunión', panel: 'hoy', color: 'blanco', luz: 0.5, lados: [icono('calendario'), '5 min'], lee: 'reunión de equipo en 5 minutos', texto: 'El borde se va cerrando hasta la hora de tu reunión. Necesita acceso a tu calendario.' },
    temporizador: { opcion: 'Temporizador', panel: 'notas', color: 'celeste', luz: 0.97, lados: [icono('crono'), '<span class="queda-t">14:38</span>'], lee: 'temporizador en marcha', texto: 'El borde se vacía con el tiempo. Prueba a escribir «temporizador 5 min» en el notch.' },
    trabaja: { opcion: 'Trabaja', panel: 'agentes', color: 'blanco', luz: 'corre', lados: [icono('destellos'), '<i>4 min</i>'], lee: 'un agente trabaja desde hace 4 minutos', texto: 'Una luz recorre el borde mientras tu agente trabaja. Nada más se mueve.' },
    musica: { opcion: 'Música', panel: 'inicio', color: 'cancion', luz: 0.36, lados: ['<span class="tapa"></span>', '<span class="barras"><i></i><i></i><i></i><i></i><i></i></span>'], lee: 'Vuelo corto, de Los Colibríes', texto: 'El borde avanza con la canción, con los colores de su carátula.' },
    nada: { panel: 'inicio', lee: 'sin avisos', texto: '' },
  };

  // El borde de una forma de an × al: baja por la izquierda, cruza y sube por la derecha.
  function contorno(an, al) {
    const m = 0.9, r = 13, s = 6;
    return `M${-s} ${m}Q${m} ${m} ${m} ${s + m}V${al - r}Q${m} ${al - m} ${r} ${al - m}H${an - r}Q${an - m} ${al - m} ${an - m} ${al - r}V${s + m}Q${an - m} ${m} ${an + s} ${m}`;
  }
  const medida = (nombre) => parseFloat(getComputedStyle(document.documentElement).getPropertyValue(nombre));

  function pastilla(nombre) {
    const { lados, luz, color } = escenas[nombre];
    if (!lados) return '';
    const camino = `d="${contorno(medida('--activo-an'), medida('--alto-barra'))}" pathLength="100"`;
    const modo = typeof luz === 'number' ? 'avanza' : luz;
    return `<svg class="luz ${color}" data-luz="${modo}" aria-hidden="true">${luz === 'corre' ? `<path class="base" ${camino}/>` : ''}<path class="trazo" ${camino}${modo === 'avanza' ? ` style="--parte:${luz * 100}"` : ''}/></svg>`
      + `<span class="lado ${color}">${lados[0]}</span><span class="lado ${color}">${lados[1]}</span>`;
  }

  // ---- Secciones del notch abierto

  const secciones = [['inicio', 'Inicio', 'casa'], ['agentes', 'Agentes', 'destellos'], ['hoy', 'Hoy', 'calendario'], ['bandeja', 'Bandeja', 'bandeja'], ['notas', 'Notas', 'nota']];
  const barrita = `<div class="barrita" role="group" aria-label="Secciones del notch">${secciones.map(([id, nombre, dibujo]) => `<button type="button" data-ir="${id}" aria-label="${nombre}" title="${nombre}" aria-pressed="false">${icono(dibujo)}</button>`).join('')}</div>`;

  const cabeza = (nombre, lado = '') => `<p class="cabeza"><span>${nombre}</span><span>${lado}</span></p>`;
  const nivel = (parte) => `<span class="nivel"><i style="width:${parte}%"></i></span>`;
  const agentes = [['tienda-web', 'te espera', 'naranja'], ['app-notas', 'trabajando · 4 min', ''], ['blog', 'terminó · 1 min', '']];
  const limites = [['Codex', 72], ['Claude', 64]];

  const paneles = {
    inicio: `${cabeza('Inicio')}<div class="cancion"><span class="caratula"></span><div><p class="titulo">Vuelo corto</p><p class="artista">Los Colibríes</p>
      <div class="botones"><button type="button" data-musica="atras" aria-label="Volver al inicio">${icono('atras')}</button><button type="button" data-musica="tocar" aria-label="Reproducir o pausar">${icono('tocar')}</button><button type="button" data-musica="adelante" aria-label="Adelantar 15 segundos">${icono('adelante')}</button>${nivel(36)}</div></div></div>
      <p class="pie-panel"><span><i class="punto naranja"></i>tienda-web te espera</span><span>Reunión de equipo · 4:00 p. m.</span></p>`,

    agentes: `${cabeza('Agentes')}<ul class="filas">${agentes.map(([proyecto, estado, color]) => `<li><i class="punto ${color}"></i><b>${proyecto}</b><span class="${color}">${estado}</span></li>`).join('')}</ul>
      <p class="pie-panel limites">${limites.map(([n, v]) => `<span>${n}${nivel(v)}${v} %</span>`).join('')}</p>`,

    hoy: `${cabeza('Hoy', 'mié 30')}<div class="cita"><div><b>Reunión de equipo</b><span>4:00 p. m. · en 5 min</span></div><span class="chico si" aria-hidden="true">Unirme</span></div>
      <ul class="filas"><li><b>Revisar propuesta</b><span>5:30 p. m.</span></li></ul>`,

    bandeja: `${cabeza('Bandeja')}<div class="archivos"><p><span class="mini uno"></span>Captura 1.png</p><p><span class="mini dos"></span>Captura 2.png</p><p class="airdrop"><span class="mini">${icono('compartir')}</span>AirDrop</p></div>`,

    notas: `${cabeza('Notas')}<form class="escribe"><input type="text" maxlength="60" autocomplete="off" aria-label="Escribe una nota o un temporizador" placeholder="Escribe una nota o «temporizador 5 min»"></form>
      <ul class="filas notas"><li><b>Comprar café</b><span>ahora</span></li><li><b>Llevar el cargador</b><span>ahora</span></li></ul>`,

    permiso: `<p class="cabeza"><span class="naranja">Permiso</span></p><p class="orden">Bash: npm run build</p>
      <div class="respuestas"><p><b>tienda-web</b><span>Claude · <span class="cuenta">0:45</span></span></p><button type="button" class="chico" data-responde="no">Rechazar</button><button type="button" class="chico si" data-responde="si">Permitir</button></div>`,
  };

  // ---- Íconos (dibujados para esta web)

  const trazo = 'fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"';
  const iconos = `
<symbol id="i-destellos" viewBox="0 0 24 24"><path d="M9 4c.8 5 2.3 6.5 7.5 7.5C11.3 12.5 9.8 14 9 19c-.8-5-2.3-6.5-7.5-7.5C6.7 10.5 8.2 9 9 4Zm9.5-2.5c.4 2.3 1 3 3.5 3.5-2.5.5-3.1 1.2-3.5 3.5-.4-2.3-1-3-3.5-3.5 2.5-.5 3.1-1.2 3.5-3.5ZM18 15c.4 2.4 1.2 3.2 4 3.7-2.8.5-3.6 1.3-4 3.8-.4-2.5-1.2-3.3-4-3.8 2.8-.5 3.6-1.3 4-3.7Z"/></symbol>
<symbol id="i-casa" viewBox="0 0 24 24"><path ${trazo} d="M3 11.5 12 4l9 7.5M5.5 10v10h13V10M10 20v-6h4v6"/></symbol>
<symbol id="i-calendario" viewBox="0 0 24 24"><rect ${trazo} x="3" y="4" width="18" height="16.5" rx="3"/><path ${trazo} d="M3.5 9h17M8 13h.01M12 13h.01M16 13h.01M8 16.5h.01M12 16.5h.01"/></symbol>
<symbol id="i-bandeja" viewBox="0 0 24 24"><path ${trazo} d="M3 13 6 5.5h12L21 13v5.5H3V13h5.5c.5 2 1.8 3 3.5 3s3-1 3.5-3H21"/></symbol>
<symbol id="i-nota" viewBox="0 0 24 24"><rect ${trazo} x="3" y="4" width="18" height="16.5" rx="3"/><path ${trazo} d="M3.5 8.5h17M7.5 12.5h9M7.5 16h5"/></symbol>
<symbol id="i-crono" viewBox="0 0 24 24"><path ${trazo} d="M12 3.5a8.7 8.7 0 1 1-6.7 3.1M12 3.5V7M12 12.5 8.5 9"/></symbol>
<symbol id="i-compartir" viewBox="0 0 24 24"><path ${trazo} d="M8.5 9.5H6V21h12V9.5h-2.5M12 15V3M8.5 6 12 2.7 15.5 6"/></symbol>
<symbol id="i-atras" viewBox="0 0 24 24"><path d="M11.5 6v12L2 12l9.5-6ZM22 6v12l-9.5-6L22 6Z"/></symbol>
<symbol id="i-adelante" viewBox="0 0 24 24"><path d="M12.5 6v12l9.5-6-9.5-6ZM2 6v12l9.5-6L2 6Z"/></symbol>
<symbol id="i-pausa" viewBox="0 0 24 24"><rect x="5" y="4" width="5" height="16" rx="1.2"/><rect x="14" y="4" width="5" height="16" rx="1.2"/></symbol>
<symbol id="i-tocar" viewBox="0 0 24 24"><path d="M6 3.8v16.4c0 .7.7 1.1 1.3.7l13.2-8.2c.6-.3.6-1.1 0-1.4L7.3 3.1C6.7 2.7 6 3.1 6 3.8Z"/></symbol>`;

  // ---- Pintar

  const panel = (nombre) => `<div class="panel" data-de="${nombre}">${paneles[nombre]}</div>`;

  function pintarFijos(raiz = document) {
    for (const n of raiz.querySelectorAll('.notch[data-cerrado]')) {
      n.dataset.escena = n.dataset.cerrado;
      n.innerHTML = `<div class="pastilla">${pastilla(n.dataset.cerrado)}</div>`;
    }
    for (const n of raiz.querySelectorAll('.notch[data-panel-fijo]')) {
      n.dataset.abierto = 'si';
      n.dataset.panel = n.dataset.panelFijo;
      n.inert = true;
      n.innerHTML = panel(n.dataset.panelFijo) + barrita;
      n.querySelector(`[data-ir="${n.dataset.panelFijo}"]`)?.setAttribute('aria-pressed', 'true');
    }
  }

  document.body.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true"><linearGradient id="luz-cancion"><stop stop-color="#ffa45c"/><stop offset="1" stop-color="#ff6f91"/></linearGradient>${iconos}</svg>`);
  pintarFijos();
  return { escenas, pastilla, panel, barrita, paneles: Object.keys(paneles), pintarFijos };
})();
