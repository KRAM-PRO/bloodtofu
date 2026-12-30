# BloodTofu

**Un motor experimental de infraestructura como código escrito en [Blood](https://github.com/anomalyco/blood).** La versión 0.1.0 gestiona un recurso `random_pet` con el proveedor real [`hashicorp/random` 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/tag/v3.9.1) del registro de OpenTofu. El CLI `btofu` habla directamente con el proveedor mediante gRPC. Funciona sin instalar Terraform ni OpenTofu.

## Inicio rápido

Necesitas [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28), Clang 16 o posterior, Git, Make, `/usr/bin/curl` y `/usr/bin/uname`. La prueba de integración se ejecutó en macOS con Apple Silicon. El código también incluye hashes para Linux x86_64 y arm64 y para macOS x86_64. Esas plataformas quedan pendientes de validación.

```sh
git clone https://github.com/KRAM-PRO/bloodtofu.git
cd bloodtofu
blood pkg fetch
make build
cd examples/random_pet
../../btofu init
../../btofu schema
../../btofu validate
../../btofu plan
../../btofu apply
../../btofu apply
```

El [ejemplo](examples/random_pet/main.tf) pide un nombre de dos palabras. El primer `apply` lo genera y guarda el resultado. El segundo comprueba el estado y lo conserva. Esta es una salida de la prueba real.

```text
Plan: 1 to add, 0 to change, 0 to destroy. (+ random_pet.example)
Created: random_pet.example
name = "strong-cub"

No changes: random_pet.example
name = "strong-cub"
```

El nombre de tu primera ejecución será aleatorio. Puedes ver qué llamadas recibe el proveedor y, cuando termines, eliminar el recurso de prueba.

```sh
BTOFU_TRACE=1 ../../btofu plan
../../btofu destroy --yes
```

## Alcance de la versión 0.1.0

| Comando | Comportamiento |
| --- | --- |
| `init` | Consulta el registro público y descarga la versión fijada para la plataforma local. |
| `schema` | Muestra los tipos que anuncia el proveedor. En esta versión el motor solo gestiona `random_pet`. |
| `validate` | Comprueba la configuración local y llama a `ValidateResourceTypeConfig`. |
| `plan` | Consulta el estado previo y solicita un plan al proveedor sin aplicarlo ni guardar estado nuevo. |
| `apply` | Vuelve a planificar, crea el recurso si falta y escribe el estado de forma atómica. |
| `destroy --yes` | Solicita y aplica la eliminación. Borra el estado una vez que el proveedor confirma el resultado. |

El directorio debe contener un único archivo `.tf` o `.tofu` con un recurso `random_pet`. El analizador admite un subconjunto de HCL con etiquetas ASCII, comentarios de línea, cadenas simples sin escapes y estos atributos opcionales.

| Atributo | Valor predeterminado | Valores admitidos |
| --- | --- | --- |
| `length` | `2` | Entero de 1 a 10 |
| `separator` | `"-"` | Cadena literal, incluso vacía |
| `prefix` | Ausente | Cadena literal no vacía |

Se acepta una salida opcional que haga referencia a `random_pet.<nombre>.id`. Si declaras `required_providers`, usa la fuente y la versión exactas del ejemplo. Un cambio de atributos requiere confirmar la destrucción y ejecutar `apply` de nuevo. Para cambiar el nombre del recurso, destruye el anterior con su nombre original.

**Usa un directorio de pruebas independiente.** El estado local `.bloodtofu/state.json` tiene un formato propio. BloodTofu no lee ni migra archivos `.tfstate`. Tampoco admite módulos, variables, expresiones generales, otros proveedores, backends remotos ni planes guardados. Blood está en fase prealfa. Evita su uso en producción.

## Cómo funciona

1. [El cliente del registro](registry.blood) descubre `providers.v1` y consulta los [metadatos de descarga](https://opentofu.org/docs/internals/provider-registry-protocol/). Usa curl para HTTPS. Compara el SHA-256 del archivo con el valor fijado en el código al descargarlo y antes de cada ejecución.
2. [El transporte](transport.blood) arranca el proveedor en un directorio temporal con un entorno mínimo, valida el protocolo y el proceso del otro extremo del socket Unix, y usa HTTP/2 local para las llamadas gRPC.
3. [El cliente del proveedor](provider.blood) implementa las operaciones necesarias de [tfplugin5](https://github.com/opentofu/opentofu/blob/v1.12.0/docs/plugin-protocol/tfplugin5.8.proto). Usa Protobuf y MessagePack y transmite al proveedor el plan y sus datos privados.
4. [El motor](engine.blood) conserva el estado del proveedor. El CLI bloquea el directorio durante cada operación para impedir escrituras concurrentes.

Los hashes proceden de la [lista firmada de la versión 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/download/v3.9.1/terraform-provider-random_3.9.1_SHA256SUMS). Al preparar esta versión se verificó la firma con la clave de proveedores de OpenTofu `E3E6 E43D 84CB 852E ADB0 051D 0C0A F313 E5FD 9F80`. El CLI usa esos hashes fijados y no requiere GnuPG.

## Pruebas

Desde la raíz del repositorio ejecuta ambos comandos.

```sh
make check
make integration
```

`make check` comprueba tipos, lint y pruebas unitarias. [La integración](tests/integration.sh) descarga de nuevo el proveedor en un directorio temporal y necesita acceso HTTPS, permiso para ejecutar en `/tmp` y sockets Unix locales. Comprueba el plan, la creación, la idempotencia, la eliminación, un prefijo personalizado, el rechazo de estado dañado y la detección de un ZIP modificado. No requiere credenciales de nube.

BloodTofu es un proyecto independiente de KRAM-PRO.
