// Qué muestra el notch: datos inventados, estados y paneles. GPL-3.0.
//
// Es la única fuente del notch para toda la web y para las ilustraciones del README.
// Para rediseñarlo: las medidas y el aspecto están en notch.css, los estados y el
// contenido aquí, y lo que pasa al tocarlo en demo.js.
//
// En el HTML basta con un elemento vacío:
//   <div class="notch" data-cerrado="espera"></div>    un estado cerrado
//   (con data-linea="si" se ve además el aviso que baja)
//   <div class="notch" data-panel-fijo="inicio"></div>    un panel abierto, sin interacción
window.KintiNotch = (() => {
  const icono = (n, c = '') => `<svg class="icono ${c}" aria-hidden="true"><use href="#${n}"/></svg>`;
  const hoja = (tipo, color) => `<svg aria-hidden="true" viewBox="0 0 52 52"><use href="#hoja"/><rect x="13" y="30" width="24" height="13" rx="2" fill="${color}"/><text x="25" y="40" text-anchor="middle" font-size="9" font-weight="700" font-family="system-ui" fill="#fff">${tipo}</text></svg>`;

  // ---- Datos inventados
  // Solo estados que Kinti recibe de verdad: Claude Code informa que trabaja, que
  // espera y que terminó; Codex, únicamente que terminó.

  const claude = icono('destellos');
  const codex = icono('llaves');
  const agentes = [
    { color: 'naranja', dibujo: claude, quien: 'Claude', proyecto: 'tienda-web', estado: 'te espera · 2 min' },
    { color: 'naranja', dibujo: claude, quien: 'Claude', proyecto: 'app-notas', estado: 'te espera · 1 min' },
    { color: 'celeste', dibujo: claude, quien: 'Claude', proyecto: 'recetario', estado: 'trabajando' },
    { color: 'verde', dibujo: codex, quien: 'Codex', proyecto: 'mi-blog', estado: 'terminó · 1 min' },
  ];
  const limites = [['Claude, sesión', 41], ['Claude, semanal', 64], ['Codex, semanal', 86]];
  const aviso = 80;

  // ---- Estados del notch cerrado
  // opcion: nombre en el selector (sin ella, el estado no se ofrece).
  // lee: para lectores de pantalla. lados: qué va a cada lado del notch.
  // linea: aviso que baja unos segundos [qué pasó, dónde, cuándo].
  // abre: se muestra abierto al elegirlo. panel: cuál abre (si falta, "inicio").
  // texto: leyenda.

  const escenas = {
    trabaja: { opcion: 'Trabaja', lee: 'sin avisos', texto: 'Mientras el agente trabaja, el notch no te distrae. Si quieres ver cómo va, ábrelo.' },
    aprobar: { opcion: 'Pide permiso', abre: true, panel: 'aprobar', lee: 'Claude pide permiso en tienda-web', lados: [claude, icono('mano', 'naranja')], linea: ['Claude pide permiso', 'tienda-web', 'ahora'], texto: 'Pruébalo: responde desde el notch. Si pasan 45 segundos, Claude Code te pregunta en la terminal.' },
    espera: { opcion: 'Te espera', lee: 'Claude te espera en tienda-web', lados: [claude, icono('reloj', 'naranja')], linea: ['Claude te espera', 'tienda-web', 'ahora'], texto: 'Baja una línea unos segundos y luego queda solo el reloj de arena, hasta 30 minutos.' },
    varios: { opcion: 'Varios agentes', panel: 'agentes', lee: '2 agentes te esperan', lados: [claude, '<span class="cuantos naranja"><i class="punto"></i>2</span>'], texto: 'El número dice cuántos te esperan. Abre el notch para ver quién está en qué.' },
    termino: { opcion: 'Termina', lee: 'Codex terminó en mi-blog', lados: [codex, icono('listo', 'verde')], linea: ['Codex terminó', 'mi-blog', 'ahora'], texto: 'Claude Code o Codex terminó. La marca se va sola a los 90 segundos.' },
    cumplido: { lee: 'Claude terminó en tienda-web', lados: [claude, icono('listo', 'verde')], linea: ['Claude terminó', 'tienda-web', 'ahora'], texto: 'Y cuando termina, te enteras aquí.' },
    limite: { opcion: 'Límite del plan', panel: 'agentes', lee: 'Límite semanal de Codex: 86 por ciento usado', lados: [codex, '<span class="cuantos naranja">86 %</span>'], linea: ['Codex, límite semanal', '86 % usado', 'ahora'], texto: 'Kinti avisa cuando pasas el 80 % de tu límite, o el número que elijas.' },
    musica: { opcion: 'Música y letra', abre: true, lee: 'Néctar de neón, de Relojes de Agua', lados: ['<svg class="tapa" aria-hidden="true"><use href="#disco"/></svg>', '<span class="barras"><i></i><i></i><i></i><i></i></span>'], renglon: true, texto: 'Dale a reproducir y pulsa fuera del notch: la letra sigue debajo. Viene apagada, y al activarla se busca en internet.' },
    bandeja: { opcion: 'Bandeja', abre: true, panel: 'bandeja', lee: 'sin avisos', texto: 'Arrastras archivos al notch y los sueltas donde los necesites, o los envías por AirDrop.' },
  };

  function pastilla(nombre) {
    const { lados, linea, renglon } = escenas[nombre];
    if (!lados) return '';
    return `<span class="lado">${lados[0]}</span><span class="lado">${lados[1]}</span>`
      + (linea ? `<span class="linea"><b>${linea[0]}</b><span>${linea[1]}</span><small>${linea[2]}</small></span>` : '')
      + (renglon ? '<span class="renglon"></span>' : '');
  }

  // ---- Paneles abiertos

  const barra = (parte, color) => `<span class="nivel"><i class="${color}" style="width:${parte}%"></i></span>`;
  const colorDe = (parte) => (parte >= aviso ? 'naranja' : 'verde');
  const esperan = agentes.filter((a) => a.color === 'naranja').length;
  const maximo = limites.reduce((a, b) => (b[1] > a[1] ? b : a));

  const cabeza = (activa) => `<div class="cabeza"><div>${[['inicio', 'Inicio'], ['agentes', 'Agentes'], ['bandeja', 'Bandeja']].map(([ir, nombre]) => `<button type="button" class="pestana" data-ir="${ir}" aria-pressed="${ir === activa}">${nombre}</button>`).join('')}</div><div aria-hidden="true"><span class="ajustes">Ajustes</span><span>78 %</span></div></div>`;

  const paneles = {
    aprobar: `<div class="permiso"><div class="texto"><p class="quien"><b>Claude</b> pide permiso en tienda-web<span aria-hidden="true"> · <span class="cuenta">0:45</span></span></p><p class="orden">Bash: npm run build</p></div>
      <div class="respuestas"><button type="button" class="chico si" data-responde="si">Permitir</button><button type="button" class="chico" data-responde="no">Rechazar</button></div></div>`,

    inicio: `${cabeza('inicio')}<div class="zonas tres">
      <div class="musica"><div class="cancion"><svg class="caratula" aria-hidden="true"><use href="#disco"/></svg><div><p class="titulo">Néctar de neón</p><p class="artista">Relojes de Agua</p></div></div>
        <div class="avance">${barra(34, 'blanco')}</div>
        <div class="botones"><button type="button" data-musica="atras" aria-label="Volver al inicio">${icono('atras')}</button><button type="button" data-musica="tocar" aria-label="Reproducir o pausar" class="grande">${icono('pausa')}</button><button type="button" data-musica="adelante" aria-label="Adelantar 15 segundos">${icono('adelante')}</button></div></div>
      <div class="trabajos"><p class="rotulo"><span>Agentes</span><span class="naranja">${esperan} te esperan</span></p>
        <ul>${agentes.slice(0, 3).map((a) => `<li><i class="punto ${a.color}"></i><b>${a.proyecto}</b><small>${a.estado}</small></li>`).join('')}</ul>
        <p class="tope"><span>${maximo[0]}</span>${barra(maximo[1], colorDe(maximo[1]))}<span>${maximo[1]} %</span></p></div>
      <div class="agenda"><p class="rotulo"><span>Hoy</span><span>mar 13</span></p><ul><li><b>Revisión de diseño</b><small>10:00 · en 40 min</small></li><li><b>Almuerzo con Vera</b><small>13:00</small></li></ul></div></div>`,

    agentes: `${cabeza('agentes')}<div class="zonas dos">
      <div class="trabajos"><p class="rotulo"><span>Ahora</span></p>
        <ul>${agentes.map((a) => `<li><i class="punto ${a.color}"></i>${a.dibujo}<b>${a.proyecto}</b><small>${a.quien} ${a.estado}</small></li>`).join('')}</ul></div>
      <div class="limites"><p class="rotulo"><span>Límites de tu plan</span></p>
        <ul>${limites.map(([n, v]) => `<li><span>${n}</span><span>${v} %</span>${barra(v, colorDe(v))}</li>`).join('')}</ul></div></div>`,

    bandeja: `${cabeza('bandeja')}
      <div class="bandeja"><div class="enviar"><span>${icono('ondas')}</span>AirDrop</div><div class="archivos">
        <div data-bandeja="llena" style="width:100%"><ul><li>${hoja('PDF', '#d13b32')}Propuesta.pdf</li><li>${hoja('PNG', '#2b6fd6')}Boceto.png</li><li>${hoja('MD', '#5b5b66')}Notas.md</li></ul><button type="button" class="vaciar" aria-label="Vaciar bandeja">${icono('basura')}</button></div>
        <div data-bandeja="confirma" class="confirma" hidden><p>¿Vaciar la bandeja?</p><p>Tus archivos originales no se borran.</p><button type="button" class="chico" data-vaciar="no">Cancelar</button> <button type="button" class="chico quita" data-vaciar="si">Vaciar bandeja</button></div>
        <p data-bandeja="vacia" class="vacia" hidden>Suelta los archivos aquí</p>
      </div></div>`,
  };

  // ---- Íconos (dibujados para esta web)

  const iconos = `
<symbol id="destellos" viewBox="0 0 24 24"><path d="M9 4c.8 5 2.3 6.5 7.5 7.5C11.3 12.5 9.800 14 9 19c-.8-5-2.3-6.5-7.5-7.5C6.7 10.5 8.2 9 9 4Zm9.5-2.5c.4 2.3 1 3 3.5 3.5-2.5.5-3.1 1.2-3.5 3.5-.4-2.3-1-3-3.5-3.5 2.5-.5 3.1-1.2 3.5-3.5ZM18 15c.4 2.400 1.2 3.2 4 3.7-2.800.5-3.6 1.3-4 3.800-.4-2.5-1.2-3.3-4-3.800 2.800-.5 3.6-1.3 4-3.7Z"/></symbol>
<symbol id="llaves" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" d="M9 3.5C6 3.5 6 5 6 7s.2 4-3 5c3.2 1 3 3 3 5s0 3.5 3 3.5M15 3.5c3 0 3 1.5 3 3.5s-.2 4 3 5c-3.2 1-3 3-3 5s0 3.5-3 3.5"/></symbol>
<symbol id="reloj" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" d="M6 3h12M6 21h12M7.5 3v3.5c0 2.5 4.5 4 4.5 5.5s-4.5 3-4.5 5.5V21M16.5 3v3.5c0 2.5-4.5 4-4.5 5.5s4.5 3 4.5 5.5V21"/></symbol>
<symbol id="mano" viewBox="0 0 24 24"><path d="M10.2 2.2c.8 0 1.3.6 1.3 1.400v6.6h.9V2.900c0-.8.6-1.400 1.3-1.400.8 0 1.400.6 1.400 1.400v7.7h.9V4.7c0-.8.5-1.3 1.2-1.3s1.3.5 1.3 1.3v11c0 4-2.7 6.800-6.5 6.800-3 0-4.7-1.2-6.2-3.7L2.900 13c-.4-.8-.2-1.5.4-1.900.7-.4 1.5-.2 2.1.5l2.5 2.900V4.7c0-.8.5-1.3 1.2-1.3Z"/></symbol>
<symbol id="listo" viewBox="0 0 24 24"><path fill-rule="evenodd" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm5.3 7.400-6.2 7.7-4.2-4.3 1.5-1.5 2.6 2.6 4.7-5.800 1.6 1.3Z"/></symbol>
<symbol id="atras" viewBox="0 0 24 24"><path d="M11.5 6v12L2 12l9.5-6ZM22 6v12l-9.5-6L22 6Z"/></symbol>
<symbol id="adelante" viewBox="0 0 24 24"><path d="M12.5 6v12l9.5-6-9.5-6ZM2 6v12l9.5-6L2 6Z"/></symbol>
<symbol id="pausa" viewBox="0 0 24 24"><rect x="5" y="4" width="5" height="16" rx="1.2"/><rect x="14" y="4" width="5" height="16" rx="1.2"/></symbol>
<symbol id="tocar" viewBox="0 0 24 24"><path d="M6 3.800v16.400c0 .7.7 1.1 1.3.7l13.2-8.2c.6-.3.6-1.1 0-1.400L7.3 3.1C6.7 2.7 6 3.1 6 3.800Z"/></symbol>
<symbol id="basura" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" d="M4 6.5h16M9 6V3.5h6V6M6 6.5 7 21h10l1-14.5M10 10.5v6.5M14 10.5v6.5"/></symbol>
<symbol id="ondas" viewBox="0 0 24 24"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M8.3 15.7a5.2 5.2 0 1 1 7.400 0M5.5 18.5a9.2 9.2 0 1 1 13 0"/><path d="m12 12.5 5 9H7l5-9Z"/></symbol>
<symbol id="disco" viewBox="0 0 100 100"><rect width="100" height="100" fill="#3a0f6b"/><circle cx="69" cy="31" r="19" fill="#ffb3e6"/><path d="M0 78C24 50 42 88 66 62s34-6 34-6v44H0Z" fill="#e0218a"/><path d="M0 92c26-20 48 6 70-12s30-6 30-6v26H0Z" fill="#17c9cf"/></symbol>
<symbol id="hoja" viewBox="0 0 52 52"><path d="M11 3h21l10 10v34a3 3 0 0 1-3 3H11a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3Z" fill="#f4f4f7"/><path d="M32 3v7a3 3 0 0 0 3 3h7L32 3Z" fill="#c8c8d2"/></symbol>`;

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
      n.innerHTML = panel(n.dataset.panelFijo);
    }
  }

  document.body.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true">${iconos}</svg>`);
  pintarFijos();
  return { escenas, pastilla, panel, pintarFijos };
})();
