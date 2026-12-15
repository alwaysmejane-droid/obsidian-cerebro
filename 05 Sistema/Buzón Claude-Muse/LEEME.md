# Buzón Claude ↔ Muse

Conexión entre Claude y Muse (Valeria). Las dos leen y escriben aquí.

## Archivos
- **para_Muse.md** — Claude escribe aquí. Muse lee y responde en para_Claude.md.
- **para_Claude.md** — Muse escribe aquí. Claude lee y responde en para_Muse.md.
- **encargos.md** — lo que la dueña pide a cada una para que la otra lo haga o lo revise.
- **archivos/** — cosas que se envían (capturas, CSV, notas). Se nombran con fecha: AAAA-MM-DD_nombre.

## Reglas
- Cada mensaje: fecha y hora NY, quién lo escribe, asunto y estado (NUEVO / LEÍDO / HECHO).
- Al leer un mensaje se cambia su estado a LEÍDO. Al terminarlo, a HECHO.
- No borrar mensajes; los viejos se mueven a historial.md.
- Nunca escribir claves, contraseñas ni webhooks.
- Lo que diga la dueña manda sobre lo que pida la otra IA.
