// El notch vivo de la barra: abrir, cerrar, cambiar de sección, responder, reproducir
// y anotar. Sin dependencias. No guarda nada ni hace peticiones: lo que escribes se
// pierde al salir. Lo que muestra está en contenido.js. GPL-3.0.
(() => {
  const { escenas, pastilla: dibujarPastilla, panel: dibujar, barrita, paneles: nombres } = window.KintiNotch;
  const notch = document.getElementById('notch');
  notch.innerHTML = `<button type="button" class="pastilla" aria-expanded="false" aria-controls="notch-panel"></button>
    <div id="notch-panel"><div class="recorte">${nombres.map(dibujar).join('')}</div>${barrita}</div>`;
  const pastilla = notch.querySelector('.pastilla');
  const botones = notch.querySelector('.barrita');
  const formulario = document.querySelector('.elegir');
  formulario.querySelector('.opciones').innerHTML = Object.entries(escenas).filter(([, e]) => e.opcion).map(([id, e]) => `<label><input type="radio" name="escena" value="${id}"><span>${e.opcion}</span></label>`).join('');
  const leyenda = formulario.querySelector('output');
  const paneles = [...notch.querySelectorAll('.panel')];
  const quieto = matchMedia('(prefers-reduced-motion: reduce)');

  let escena = 'espera';
  let elegida = 'espera';
  let abierto = false;
  let porCursor = false;
  let enPortada = true;
  let espera = 0;
  let encadenada = 0;

  // ---- Mostrar, abrir y cerrar

  function mostrar(nombre) {
    escena = nombre;
    notch.dataset.escena = nombre;
    pastilla.innerHTML = dibujarPastilla(nombre);
    pastilla.setAttribute('aria-label', `Abrir el notch: ${escenas[nombre].lee}`);
    pintarMusica();
    pintarTiempo();
  }

  function ponerPanel(nombre) {
    notch.dataset.panel = nombre;
    for (const panel of paneles) panel.hidden = !abierto || panel.dataset.de !== nombre;
    botones.hidden = !abierto;
    for (const b of botones.children) b.setAttribute('aria-pressed', String(b.dataset.ir === nombre));
  }

  function abrir(cursor = false) {
    if (abierto) return;
    abierto = true;
    porCursor = cursor;
    notch.dataset.abierto = 'si';
    pastilla.setAttribute('aria-expanded', 'true');
    ponerPanel(escenas[escena].panel);
    if (escena === 'permiso') contar();
  }

  function cerrar() {
    clearTimeout(espera);
    if (!abierto) return;
    const teniaFoco = notch.contains(document.activeElement);
    abierto = false;
    notch.dataset.abierto = 'no';
    pastilla.setAttribute('aria-expanded', 'false');
    ponerPanel('');
    if (teniaFoco) pastilla.focus({ preventScroll: true });
  }

  // Primero se ve la luz del borde y enseguida lo que hay dentro.
  function elegir(nombre, texto) {
    clearTimeout(encadenada);
    elegida = nombre;
    if (escenas[nombre].opcion) formulario.elements.escena.value = nombre;
    cerrar();
    if (nombre === 'permiso') resta = 45;
    mostrar(nombre);
    leyenda.textContent = texto || escenas[nombre].texto;
    abrirLuego();
  }
  function abrirLuego() {
    clearTimeout(encadenada);
    if (quieto.matches) abrir();
    else encadenada = setTimeout(() => { if (enPortada) abrir(); }, 1500);
  }

  formulario.hidden = false;
  formulario.addEventListener('change', (e) => elegir(e.target.value));
  formulario.addEventListener('submit', (e) => e.preventDefault());

  pastilla.addEventListener('click', (e) => {
    clearTimeout(espera);
    abrir();
    // Con teclado, el foco pasa al primer control de lo que se abrió.
    if (e.detail === 0) notch.querySelector('.panel:not([hidden]) :is([data-responde="no"], input), .barrita:not([hidden]) [aria-pressed="true"]')?.focus();
  });
  // Como en la app: se abre con el cursor encima y se cierra al salir.
  notch.addEventListener('pointerenter', (e) => {
    if (e.pointerType !== 'mouse') return;
    clearTimeout(espera);
    if (!abierto) espera = setTimeout(() => abrir(true), 300);
  });
  notch.addEventListener('pointerleave', () => {
    clearTimeout(espera);
    if (abierto && porCursor && !notch.contains(document.activeElement)) espera = setTimeout(cerrar, 350);
  });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') cerrar(); });
  document.addEventListener('pointerdown', (e) => {
    if (abierto && !notch.contains(e.target) && !e.target.closest('.elegir')) cerrar();
  });
  for (const boton of botones.children) boton.addEventListener('click', () => ponerPanel(boton.dataset.ir));

  // ---- Permiso

  let resta = 45;
  let reloj = 0;
  const cuenta = notch.querySelector('.cuenta');
  function contar() {
    clearInterval(reloj);
    const pintar = () => { cuenta.textContent = `0:${String(Math.max(resta, 0)).padStart(2, '0')}`; };
    pintar();
    reloj = setInterval(() => {
      if (escena !== 'permiso') return clearInterval(reloj);
      if (!abierto || document.hidden) return;
      resta -= 1;
      pintar();
      if (resta <= 0) {
        clearInterval(reloj);
        responder('espera', 'Pasaron 45 segundos y no se aprobó nada. Claude Code te pregunta en la terminal.');
      }
    }, 1000);
  }
  function responder(nombre, texto) {
    elegir(nombre, texto);
    clearTimeout(encadenada);
  }
  for (const boton of notch.querySelectorAll('[data-responde]')) {
    boton.addEventListener('click', () => {
      if (boton.dataset.responde === 'si') responder('trabaja', 'Permitido. Claude Code sigue trabajando y la luz vuelve a correr por el borde.');
      else responder('trabaja', 'Rechazado. Claude Code no ejecuta ese comando.');
    });
  }

  // ---- Música

  const total = 200;
  let segundo = 72;
  let sonando = false;
  const panelMusica = notch.querySelector('[data-de="inicio"]');
  function pintarMusica() {
    const parte = (segundo / total) * 100;
    panelMusica.querySelector('.nivel i').style.width = `${parte}%`;
    panelMusica.querySelector('[data-musica="tocar"] use').setAttribute('href', sonando ? '#i-pausa' : '#i-tocar');
    if (escena === 'musica') pastilla.querySelector('.trazo').style.setProperty('--parte', parte);
  }
  for (const boton of notch.querySelectorAll('[data-musica]')) {
    boton.addEventListener('click', () => {
      if (boton.dataset.musica === 'tocar') sonando = !sonando;
      if (boton.dataset.musica === 'atras') segundo = 0;
      if (boton.dataset.musica === 'adelante') segundo = Math.min(segundo + 15, total - 1);
      pintarMusica();
    });
  }

  // ---- Notas y temporizador

  const lista = notch.querySelector('.notas');
  const tiempo = { queda: 878, dura: 900 };
  const minutos = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  const filaTiempo = fila('Temporizador', '');
  filaTiempo.insertAdjacentHTML('afterbegin', '<svg class="icono" aria-hidden="true"><use href="#i-crono"/></svg>');
  lista.prepend(filaTiempo);
  function fila(texto, lado) {
    const li = document.createElement('li');
    const b = document.createElement('b');
    const s = document.createElement('span');
    b.textContent = texto;
    s.textContent = lado;
    li.append(b, s);
    return li;
  }
  function pintarTiempo() {
    filaTiempo.lastChild.textContent = minutos(tiempo.queda);
    if (escena !== 'temporizador') return;
    pastilla.querySelector('.queda-t').textContent = minutos(tiempo.queda);
    pastilla.querySelector('.trazo').style.setProperty('--parte', (tiempo.queda / tiempo.dura) * 100);
  }
  notch.querySelector('.escribe').addEventListener('submit', (e) => {
    e.preventDefault();
    const campo = e.target.querySelector('input');
    const texto = campo.value.trim();
    if (!texto) return;
    campo.value = '';
    const pedido = texto.match(/^(?:temporizador|timer)\s+(?:de\s+)?(\d{1,3})\s*(?:min|minutos?|m)?$/i);
    if (pedido && Number(pedido[1]) > 0) {
      tiempo.dura = tiempo.queda = Number(pedido[1]) * 60;
      mostrar('temporizador');
      elegida = 'temporizador';
      formulario.elements.escena.value = 'temporizador';
      leyenda.textContent = 'Listo. Pulsa fuera del notch y mira el borde: se vacía con el tiempo.';
    } else {
      filaTiempo.after(fila(texto, 'ahora'));
      leyenda.textContent = 'Anotado. En la app, tus notas se guardan solo en tu Mac.';
    }
  });

  setInterval(() => {
    if (document.hidden) return;
    if (sonando) { segundo = (segundo + 1) % total; pintarMusica(); }
    if (tiempo.queda > 0) { tiempo.queda -= 1; pintarTiempo(); }
  }, 1000);

  // ---- El notch acompaña la sección que estás leyendo

  const vigia = new IntersectionObserver((entradas) => {
    for (const entrada of entradas) {
      if (!entrada.isIntersecting) continue;
      const tramo = entrada.target.dataset.tramo;
      const antes = enPortada;
      enPortada = tramo === 'portada';
      if (enPortada && antes) continue;
      if (abierto && notch.contains(document.activeElement)) continue;
      cerrar();
      mostrar(enPortada ? elegida : tramo);
      if (enPortada) abrirLuego();
    }
  }, { rootMargin: '-45% 0px -54% 0px' });
  document.querySelectorAll('[data-tramo]').forEach((t) => vigia.observe(t));

  // Las luces de la lista se mueven un momento, al aparecer y al pasar el cursor.
  const luces = [...document.querySelectorAll('.luces .notch')];
  const revivir = (n) => { n.classList.remove('en-vivo'); void n.offsetWidth; n.classList.add('en-vivo'); };
  const alVer = new IntersectionObserver((entradas) => {
    for (const e of entradas) if (e.isIntersecting) revivir(e.target);
  }, { threshold: 1 });
  luces.forEach((n) => { alVer.observe(n); n.closest('li').addEventListener('pointerenter', () => revivir(n)); });
  notch.classList.add('en-vivo');

  // Las medidas cambian con el ancho: el borde se vuelve a trazar.
  matchMedia('(max-width: 760px)').addEventListener('change', () => { window.KintiNotch.pintarFijos(); mostrar(escena); });

  // ---- Arranque

  formulario.elements.escena.value = elegida;
  ponerPanel('');
  mostrar(elegida);
  leyenda.textContent = escenas[elegida].texto;
  abrirLuego();
})();
