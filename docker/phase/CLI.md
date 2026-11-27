# Phase CLI: proyectos y varias máquinas

**Idea clave:** Phase centraliza los secretos. La CLI los obtiene e inyecta como
variables de entorno al arrancar tu aplicación; no necesitas copiarlos a `.env`
ni instalar un SDK en Go.

## 1. Vincular el proyecto

Instala [Phase CLI](https://docs.phase.dev/cli/usage) y crea una aplicación en la
consola de Phase, por ejemplo `mi-api`. Desde la carpeta de tu proyecto:

```sh
export PHASE_HOST=https://secrets.lab.gabrielro.com
phase auth
phase apps list
phase init --app-id <ID_DE_MI_API> --env development
```

Usa el ID y el nombre de ambiente que muestre `phase apps list`.
`phase init` guarda el vínculo del proyecto en `.phase.json`; no descarga un `.env`.
`PHASE_HOST` debe estar definido en cada terminal donde hagas esta configuración.

## 2. Usarlo con Go (ejemplo)

```sh
phase run --env development 'go run .'
```

En tu código, usa `os.Getenv` y valida los valores requeridos:

```go
dbURL := os.Getenv("DATABASE_URL")
if dbURL == "" {
    log.Fatal("DATABASE_URL es obligatorio")
}
```

El ejemplo asume los imports `os` y `log`. No registres el valor del secreto.

## 3. Crear secretos

Ejemplo de un valor aleatorio, oculto al agente:

```sh
phase secrets create JWT_SECRET --random hex --length 32 --type sealed --env development
```

También puedes pedirle al agente:

> En la aplicación `mi-api`, ambiente `development`, crea `JWT_SECRET` aleatorio
> como `sealed`, sin mostrar su valor.

- **config:** valores no sensibles, como puertos; el agente puede verlos.
- **secret:** valores sensibles, ocultos al agente si activaste el enmascarado.
- **sealed:** valores siempre ocultos al agente.

Para una API key existente de un proveedor, introdúcela tú en la consola de
Phase o ejecuta `phase secrets create NOMBRE --env development` de forma
interactiva en tu terminal. No la pegues en el chat.

## 4. Cómo se sincroniza entre máquinas

No hay sincronización automática de archivos: ambos equipos consultan la
**misma aplicación y ambiente en Phase** cuando ejecutan `phase run`.
Si cambias un secreto, vuelve a arrancar el proceso para recibir el nuevo valor;
un proceso que ya está corriendo no se actualiza automáticamente.

En otra máquina:

1. Clona el proyecto e instala Go y Phase CLI.
2. Conéctate a la LAN o a Tailscale con el DNS privado funcionando.
3. Repite el paso 1 con la misma aplicación y ambiente.
4. Ejecuta `phase run --env development 'go run .'`.

Cada equipo se autentica por separado. No copies tokens, el llavero de Phase,
contraseñas ni `.env` entre máquinas, ni los subas a Git.

Si usarás un agente en ese equipo, ejecuta **tú** `phase ai enable`, elige
OpenCode y **Mask values**. La skill no sustituye la autenticación de la CLI.

**Rotación:** cambiar `DATABASE_PASSWORD` en Phase no cambia la contraseña del
servidor PostgreSQL. Debes coordinar ambos cambios y reiniciar la aplicación.
