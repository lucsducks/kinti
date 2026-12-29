// El notch vivo de la barra: abrir, cerrar, responder, reproducir y vaciar.
// Sin dependencias. No guarda nada ni hace peticiones. Lo que muestra está en
// contenido.js. GPL-3.0.
(() => {
  const { escenas, icono, panel: dibujar } = window.KintiNotch;
  const notch = document.getElementById('notch');
  notch.innerHTML = `<button type="button" class="pastilla" aria-expanded="false" aria-controls="notch-panel"></button>
    <div class="recorte" id="notch-panel">${['aprobar', 'inicio', 'bandeja'].map(dibujar).join('')}</div>`;
  const pastilla = notch.querySelector('.pastilla');
  const formulario = document.querySelector('.elegir');
  formulario.querySelector('.opciones').innerHTML = Object.entries(escenas).map(([id, e]) => `<label><input type="radio" name="escena" value="${id}"><span>${e.opcion}</span></label>`).join('');
  const leyenda = formulario.querySelector('output');
  const paneles = [...notch.querySelectorAll('.panel')];
  const quieto = matchMedia('(prefers-reduced-motion: reduce)');

  let escena = 'aprobar';
  let abierto = false;
  let porCursor = false;
  let enPortada = true;
  let elegida = 'aprobar';
  let espera = 0;
  let encadenada = 0;

  // ---- Mostrar, abrir y cerrar

  function mostrar(nombre) {
    escena = nombre;
    notch.dataset.escena = nombre;
    pastilla.innerHTML = escenas[nombre].pastilla;
    pastilla.setAttribute('aria-label', `Abrir el notch: ${escenas[nombre].lee}`);
    pintarMusica();
  }

  function ponerPanel(nombre) {
    notch.dataset.panel = nombre;
    for (const panel of paneles) panel.hidden = !abierto || panel.dataset.de !== nombre;
  }

  function abrir(cursor = false) {
    if (abierto) return;
    abierto = true;
    porCursor = cursor;
    notch.dataset.abierto = 'si';
    pastilla.setAttribute('aria-expanded', 'true');
    ponerPanel(escenas[escena].panel || 'inicio');
    if (escena === 'aprobar') contar();
  }

  function cerrar() {
    if (!abierto) return;
    const teniaFoco = notch.contains(document.activeElement);
    abierto = false;
    notch.dataset.abierto = 'no';
    pastilla.setAttribute('aria-expanded', 'false');
    ponerPanel('');
    if (teniaFoco) pastilla.focus({ preventScroll: true });
  }

  function elegir(nombre, texto) {
    clearTimeout(encadenada);
    elegida = nombre;
    formulario.elements.escena.value = nombre;
    cerrar();
    mostrar(nombre);
    leyenda.textContent = texto || escenas[nombre].texto;
    if (nombre === 'bandeja') ponerBandeja('llena');
    if (nombre === 'aprobar') resta = 45;
    if (escenas[nombre].abre) abrir();
  }

  formulario.hidden = false;
  formulario.addEventListener('change', (e) => elegir(e.target.value));
  formulario.addEventListener('submit', (e) => e.preventDefault());

  pastilla.addEventListener('click', (e) => {
    clearTimeout(espera);
    abrir();
    // Con teclado, el foco pasa al primer botón del panel.
    if (e.detail === 0) notch.querySelector('.panel:not([hidden]) button')?.focus();
  });
  // Como en la app: se abre tras 0,3 s con el cursor encima y se cierra al salir.
  notch.addEventListener('pointerenter', (e) => {
    if (e.pointerType !== 'mouse') return;
    clearTimeout(espera);
    if (!abierto) espera = setTimeout(() => abrir(true), 300);
  });
  notch.addEventListener('pointerleave', () => {
    clearTimeout(espera);
    if (abierto && porCursor) espera = setTimeout(cerrar, 250);
  });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') cerrar(); });
  document.addEventListener('pointerdown', (e) => {
    if (abierto && !notch.contains(e.target) && !e.target.closest('.elegir')) cerrar();
  });

  // ---- Aprobación

  let resta = 45;
  let reloj = 0;
  const cuenta = notch.querySelector('.cuenta');
  function contar() {
    clearInterval(reloj);
    cuenta.textContent = `0:${String(resta).padStart(2, '0')}`;
    reloj = setInterval(() => {
      if (escena !== 'aprobar') return clearInterval(reloj);
      if (!abierto || document.hidden) return;
      resta -= 1;
      cuenta.textContent = `0:${String(Math.max(resta, 0)).padStart(2, '0')}`;
      if (resta <= 0) {
        clearInterval(reloj);
        elegir('espera', 'Pasaron 45 segundos y no se aprobó nada. Claude Code te pregunta en la terminal.');
      }
    }, 1000);
  }
  for (const boton of notch.querySelectorAll('[data-responde]')) {
    boton.addEventListener('click', () => {
      const si = boton.dataset.responde === 'si';
      elegir('trabaja', si ? 'Permitido. Claude Code sigue trabajando.' : 'Denegado. Claude Code no ejecuta ese comando.');
      if (si) {
        encadenada = setTimeout(() => {
          if (!enPortada) return;
          elegir('termino', 'Y cuando termina, te enteras aquí.');
          pastilla.querySelector('.lado').innerHTML = icono('destellos');
          pastilla.querySelector('.nombre').textContent = 'mi-tienda';
          pastilla.setAttribute('aria-label', 'Abrir el notch: Claude terminó en mi-tienda');
        }, 2600);
      }
    });
  }

  // ---- Música

  const versos = [[0, 'Se enciende un farol en la avenida'], [7, 'y el aire se pone a zumbar'], [14, 'Media ciudad cabe en un parpadeo'], [21, 'la otra mitad echa a volar'], [28, 'Néctar de neón, quédate un rato'], [35, 'que nadie nos viene a buscar']];
  const total = 200;
  let segundo = 68;
  let sonando = false;
  const panelMusica = notch.querySelector('[data-de="inicio"]');
  const tiempo = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  function pintarMusica() {
    const verso = versos.findLast(([t]) => t <= segundo % 42)[1];
    notch.classList.toggle('sonando', sonando);
    panelMusica.querySelector('.verso').textContent = verso;
    panelMusica.querySelector('.va').textContent = tiempo(segundo);
    panelMusica.querySelector('.avance i').style.width = `${(segundo / total) * 100}%`;
    panelMusica.querySelector('.grande use').setAttribute('href', sonando ? '#pausa' : '#tocar');
    const renglon = pastilla.querySelector('.renglon');
    if (renglon) renglon.textContent = verso;
  }
  setInterval(() => {
    if (!sonando || document.hidden) return;
    segundo = (segundo + 1) % total;
    pintarMusica();
  }, 1000);
  for (const boton of notch.querySelectorAll('[data-musica]')) {
    boton.addEventListener('click', () => {
      if (boton.dataset.musica === 'tocar') sonando = !sonando;
      if (boton.dataset.musica === 'atras') segundo = 0;
      if (boton.dataset.musica === 'adelante') segundo = Math.min(segundo + 15, total - 1);
      pintarMusica();
    });
  }

  // ---- Pestañas y bandeja

  for (const boton of notch.querySelectorAll('[data-ir]')) {
    boton.addEventListener('click', () => {
      ponerPanel(boton.dataset.ir);
      notch.querySelector(`.panel:not([hidden]) [data-ir="${boton.dataset.ir}"]`).focus({ preventScroll: true });
    });
  }
  const estados = [...notch.querySelectorAll('[data-bandeja]')];
  function ponerBandeja(estado) {
    for (const e of estados) e.hidden = e.dataset.bandeja !== estado;
  }
  notch.querySelector('.vaciar').addEventListener('click', () => {
    ponerBandeja('confirma');
    notch.querySelector('[data-vaciar="no"]').focus({ preventScroll: true });
  });
  for (const boton of notch.querySelectorAll('[data-vaciar]')) {
    boton.addEventListener('click', () => {
      ponerBandeja(boton.dataset.vaciar === 'si' ? 'vacia' : 'llena');
      notch.querySelector('[data-de="bandeja"] [data-ir="bandeja"]').focus({ preventScroll: true });
    });
  }

  // ---- El aviso cambia con la sección que estás leyendo

  const tramos = [...document.querySelectorAll('[data-tramo]')];
  const vigia = new IntersectionObserver(alCruzar, { rootMargin: '-45% 0px -54% 0px' });
  function alCruzar(entradas) {
    for (const entrada of entradas) {
      if (!entrada.isIntersecting) continue;
      const tramo = entrada.target.dataset.tramo;
      const antes = enPortada;
      enPortada = tramo === 'portada';
      if (enPortada && antes) continue;
      if (abierto && notch.contains(document.activeElement)) continue;
      cerrar();
      mostrar(enPortada ? elegida : tramo);
      if (enPortada && escenas[elegida].abre) abrir();
    }
  }
  tramos.forEach((t) => vigia.observe(t));

  // ---- Arranque: se ve el aviso cerrado y enseguida se abre

  formulario.elements.escena.value = elegida;
  ponerPanel('');
  mostrar(elegida);
  leyenda.textContent = escenas[elegida].texto;
  if (quieto.matches) abrir();
  else encadenada = setTimeout(() => { if (enPortada && escena === 'aprobar') abrir(); }, 900);
})();
