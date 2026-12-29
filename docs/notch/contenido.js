// Qué muestra el notch: datos inventados, estados y paneles. GPL-3.0.
//
// Es la única fuente del notch para toda la web y para las ilustraciones del README.
// Para rediseñarlo: las medidas y el aspecto están en notch.css, los estados y el
// contenido aquí, y lo que pasa al tocarlo en demo.js.
//
// En el HTML basta con un elemento vacío:
//   <div class="notch" data-cerrado="espera"></div>    un estado cerrado
//   <div class="notch" data-panel-fijo="dia"></div>    un panel abierto, sin interacción
window.KintiNotch = (() => {
  const icono = (n, c = '') => `<svg class="icono ${c}" aria-hidden="true"><use href="#${n}"/></svg>`;
  const lados = (a, b) => `<span class="lado">${a}</span><span class="lado">${b}</span>`;
  const proyecto = (n) => `<span class="nombre">${n}</span>`;
  const hoja = (tipo, color) => `<svg aria-hidden="true" viewBox="0 0 52 52"><use href="#hoja"/><rect x="13" y="30" width="24" height="13" rx="2" fill="${color}"/><text x="25" y="40" text-anchor="middle" font-size="9" font-weight="700" font-family="system-ui" fill="#fff">${tipo}</text></svg>`;

  // ---- Estados
  // opcion: nombre en el selector. lee: para lectores de pantalla. pastilla: notch cerrado.
  // abre: se muestra abierto al elegirlo. panel: cuál abre (si falta, "inicio"). texto: leyenda.

  const escenas = {
    trabaja: { opcion: 'Trabaja', lee: 'sin avisos', pastilla: '', texto: 'Mientras el agente trabaja, el notch no te distrae. Aparece cuando te necesita o cuando termina.' },
    aprobar: { opcion: 'Pide permiso', abre: true, lee: 'Claude pide permiso en mi-tienda', panel: 'aprobar', pastilla: lados(icono('destellos'), icono('mano', 'naranja') + proyecto('mi-tienda')), texto: 'Pruébalo: responde desde el notch. Si pasan 45 segundos, Claude Code te pregunta en la terminal.' },
    espera: { opcion: 'Te espera', lee: 'Claude te está esperando en mi-tienda', pastilla: lados(icono('destellos'), icono('reloj', 'naranja') + proyecto('mi-tienda')), texto: 'Claude Code necesita tu permiso para seguir. El aviso queda hasta 30 minutos.' },
    termino: { opcion: 'Termina', lee: 'Codex terminó en mi-blog', pastilla: lados(icono('llaves'), icono('listo', 'verde') + proyecto('mi-blog')), texto: 'Claude Code o Codex terminó. El aviso se va solo a los 90 segundos.' },
    limite: { opcion: 'Límite del plan', lee: 'Límite semanal de Codex: 86 por ciento usado', pastilla: lados(icono('llaves'), '<span class="aro naranja" style="--p:86"></span><span>86%</span>'), texto: 'Codex va por el 86 % de su límite semanal. Kinti avisa desde el 80 %, o desde el número que elijas.' },
    musica: { opcion: 'Música y letra', abre: true, lee: 'Néctar de neón, de Los Relojes de Agua', pastilla: lados('<svg class="tapa" aria-hidden="true"><use href="#disco"/></svg>', '<span class="barras"><i></i><i></i><i></i><i></i></span>') + '<span class="renglon"></span>', texto: 'Dale a reproducir y pulsa fuera del notch: la letra sigue debajo. Viene apagada, y al activarla se busca en internet.' },
    bandeja: { opcion: 'Bandeja', abre: true, lee: 'sin avisos', panel: 'bandeja', pastilla: '', texto: 'Arrastras archivos al notch y los sueltas donde los necesites, o los envías por AirDrop.' },
  };

  // ---- Paneles abiertos

  const pestana = (ir, dibujo, nombre, activa) => `<button type="button" class="pestana" data-ir="${ir}" aria-pressed="${ir === activa}" aria-label="${nombre}">${icono(dibujo)}</button>`;
  const cabeza = (activa) => `<div class="cabeza"><div>${pestana('inicio', 'casa', 'Inicio', activa)}${pestana('bandeja', 'charola', 'Bandeja', activa)}</div><div aria-hidden="true">${icono('tuerca')}<span class="bateria"><b>78%</b><span class="pila"></span></span></div></div>`;

  const reproductor = (boton) => `<div class="reproductor"><div class="caratula"><svg aria-hidden="true"><use href="#disco"/></svg></div><div class="mandos"><p class="titulo">Néctar de neón</p><p class="artista">Los Relojes de Agua</p><p class="verso">Media ciudad cabe en un parpadeo</p><div class="avance"><i></i></div><div class="tiempos"><span class="va">1:08</span><span>3:20</span></div>
    <div class="botones"><span aria-hidden="true">${icono('mezclar')}</span><button type="button" data-musica="atras" aria-label="Volver al inicio">${icono('atras')}</button><button type="button" data-musica="tocar" aria-label="Reproducir o pausar" class="grande">${icono(boton)}</button><button type="button" data-musica="adelante" aria-label="Adelantar 15 segundos">${icono('adelante')}</button><span aria-hidden="true">${icono('portatil')}</span></div></div></div>`;

  const agenda = `<div class="agenda"><div class="dias"><div class="mes">abr<span>2027</span></div><div class="dia">lun<b>12</b></div><div class="dia hoy">mar<b>13</b></div><div class="dia">mié<b>14</b></div><div class="dia">jue<b>15</b></div></div>
    <ul><li style="--c:#17c9cf"><div>Revisión de diseño<small>Sala 2</small></div><small>10:00<br>10:45</small></li><li style="--c:#ff6fd0"><div>Almuerzo con Vera</div><small>13:00<br>14:00</small></li></ul></div>`;

  const paneles = {
    aprobar: `<div class="permiso"><span class="fuente">${icono('destellos')}</span><div class="texto"><p class="quien">Claude pide permiso para continuar<span class="cuenta" aria-hidden="true">0:45</span></p><p class="orden">Bash: npm run build</p><p class="donde">mi-tienda</p></div>
      <div class="respuestas"><button type="button" class="chico si" data-responde="si">Permitir</button><button type="button" class="chico" data-responde="no">Denegar</button></div></div>`,
    inicio: `${cabeza('inicio')}<div class="inicio">${reproductor('tocar')}</div>`,
    bandeja: `${cabeza('bandeja')}
        <div class="bandeja"><div class="enviar"><span>${icono('ondas')}</span>AirDrop</div><div class="archivos">
          <div data-bandeja="llena" style="width:100%"><ul><li>${hoja('PDF', '#d13b32')}Propuesta.pdf</li><li>${hoja('PNG', '#2b6fd6')}Boceto.png</li><li>${hoja('MD', '#5b5b66')}Notas.md</li></ul><button type="button" class="vaciar" aria-label="Vaciar bandeja">${icono('basura')}</button></div>
          <div data-bandeja="confirma" class="confirma" hidden><p>¿Vaciar la bandeja?</p><p>Tus archivos originales no se borran.</p><button type="button" class="chico" data-vaciar="no">Cancelar</button> <button type="button" class="chico quita" data-vaciar="si">Vaciar bandeja</button></div>
          <p data-bandeja="vacia" class="vacia" hidden>Suelta los archivos aquí</p>
        </div></div>`,
    // Solo para ilustraciones: el inicio con el calendario activado.
    dia: `${cabeza('inicio')}<div class="inicio">${reproductor('pausa')}${agenda}</div>`,
  };

  // ---- Íconos (dibujados para esta web)

  const iconos = `
<symbol id="destellos" viewBox="0 0 24 24"><path d="M9 4c.8 5 2.3 6.5 7.5 7.5C11.3 12.5 9.800 14 9 19c-.8-5-2.3-6.5-7.5-7.5C6.7 10.5 8.2 9 9 4Zm9.5-2.5c.4 2.3 1 3 3.5 3.5-2.5.5-3.1 1.2-3.5 3.5-.4-2.3-1-3-3.5-3.5 2.5-.5 3.1-1.2 3.5-3.5ZM18 15c.4 2.400 1.2 3.2 4 3.7-2.800.5-3.6 1.3-4 3.800-.4-2.5-1.2-3.3-4-3.800 2.800-.5 3.6-1.3 4-3.7Z"/></symbol>
<symbol id="llaves" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" d="M9 3.5C6 3.5 6 5 6 7s.2 4-3 5c3.2 1 3 3 3 5s0 3.5 3 3.5M15 3.5c3 0 3 1.5 3 3.5s-.2 4 3 5c-3.2 1-3 3-3 5s0 3.5-3 3.5"/></symbol>
<symbol id="reloj" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" d="M6 3h12M6 21h12M7.5 3v3.5c0 2.5 4.5 4 4.5 5.5s-4.5 3-4.5 5.5V21M16.5 3v3.5c0 2.5-4.5 4-4.5 5.5s4.5 3 4.5 5.5V21"/></symbol>
<symbol id="mano" viewBox="0 0 24 24"><path d="M10.2 2.2c.8 0 1.3.6 1.3 1.400v6.6h.9V2.900c0-.8.6-1.400 1.3-1.400.8 0 1.400.6 1.400 1.400v7.7h.9V4.7c0-.8.5-1.3 1.2-1.3s1.3.5 1.3 1.3v11c0 4-2.7 6.800-6.5 6.800-3 0-4.7-1.2-6.2-3.7L2.900 13c-.4-.8-.2-1.5.4-1.900.7-.4 1.5-.2 2.1.5l2.5 2.900V4.7c0-.8.5-1.3 1.2-1.3Z"/></symbol>
<symbol id="listo" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm5.3 7.400-6.2 7.7-4.2-4.3 1.5-1.5 2.6 2.6 4.7-5.800 1.6 1.3Z"/></symbol>
<symbol id="casa" viewBox="0 0 24 24"><path d="M12 3 2.5 11.2l1.3 1.5L5 11.7V20c0 .6.4 1 1 1h4v-6h4v6h4c.6 0 1-.4 1-1v-8.3l1.2 1 1.3-1.5L12 3Z"/></symbol>
<symbol id="charola" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M6.2 4h11.6c.8 0 1.5.5 1.800 1.2L22.5 13v5a2 2 0 0 1-2 2h-17a2 2 0 0 1-2-2v-5l2.900-7.800C4.7 4.5 5.400 4 6.2 4Zm.6 2L4.2 13H8c.4 2 1.900 3 4 3s3.6-1 4-3h3.800l-2.6-7H6.800Z"/></symbol>
<symbol id="tuerca" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2" d="M12 5.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13Zm0 3.800a2.7 2.7 0 1 0 0 5.400 2.7 2.7 0 0 0 0-5.400ZM12 2v3.5M12 18.5V22M2 12h3.5M18.5 12H22M4.900 4.900l2.5 2.5M16.6 16.6l2.5 2.5M19.1 4.900l-2.5 2.5M7.400 16.6l-2.5 2.5"/></symbol>
<symbol id="mezclar" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M2 7h3.5c5 0 6 10 11 10H21M2 17h3.5c1.7 0 2.900-1.2 3.900-2.7M12.6 9.7C13.6 8.2 14.800 7 16.5 7H21M18.5 4.5 21 7l-2.5 2.5M18.5 14.5 21 17l-2.5 2.5"/></symbol>
<symbol id="atras" viewBox="0 0 24 24"><path d="M11.5 6v12L2 12l9.5-6ZM22 6v12l-9.5-6L22 6Z"/></symbol>
<symbol id="adelante" viewBox="0 0 24 24"><path d="M12.5 6v12l9.5-6-9.5-6ZM2 6v12l9.5-6L2 6Z"/></symbol>
<symbol id="pausa" viewBox="0 0 24 24"><rect x="5" y="4" width="5" height="16" rx="1.2"/><rect x="14" y="4" width="5" height="16" rx="1.2"/></symbol>
<symbol id="tocar" viewBox="0 0 24 24"><path d="M6 3.800v16.400c0 .7.7 1.1 1.3.7l13.2-8.2c.6-.3.6-1.1 0-1.400L7.3 3.1C6.7 2.7 6 3.1 6 3.800Z"/></symbol>
<symbol id="portatil" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M4.5 16V6.5c0-.6.4-1 1-1h13c.6 0 1 .4 1 1V16M2 18.5h20"/></symbol>
<symbol id="basura" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" d="M4 6.5h16M9 6V3.5h6V6M6 6.5 7 21h10l1-14.5M10 10.5v6.5M14 10.5v6.5"/></symbol>
<symbol id="ondas" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M8.3 15.7a5.2 5.2 0 1 1 7.400 0M5.5 18.5a9.2 9.2 0 1 1 13 0"/><path d="m12 12.5 5 9H7l5-9Z"/></symbol>
<symbol id="disco" viewBox="0 0 100 100"><rect width="100" height="100" fill="#3a0f6b"/><circle cx="69" cy="31" r="19" fill="#ffb3e6"/><path d="M0 78C24 50 42 88 66 62s34-6 34-6v44H0Z" fill="#e0218a"/><path d="M0 92c26-20 48 6 70-12s30-6 30-6v26H0Z" fill="#17c9cf"/></symbol>
<symbol id="hoja" viewBox="0 0 52 52"><path d="M11 3h21l10 10v34a3 3 0 0 1-3 3H11a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3Z" fill="#f4f4f7"/><path d="M32 3v7a3 3 0 0 0 3 3h7L32 3Z" fill="#c8c8d2"/></symbol>`;

  // ---- Pintar

  const pastilla = (nombre) => escenas[nombre].pastilla;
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
      n.innerHTML = panel(n.dataset.panelFijo);
    }
  }

  document.body.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true">${iconos}</svg>`);
  pintarFijos();
  return { escenas, icono, panel, pintarFijos };
})();
