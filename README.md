# BloodTofu 0.2.0

BloodTofu es un motor experimental de infraestructura como código escrito en [Blood](https://github.com/anomalyco/blood). Su CLI, `btofu`, gestiona los diez tipos de recurso de [`hashicorp/random` 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/tag/v3.9.1), resuelve dependencias entre ellos y comparte el estado local con OpenTofu.

El motor habla directamente con el proveedor mediante gRPC. El ejecutable de OpenTofu solo interviene en las pruebas de interoperabilidad.

**Para experimentar, usa un directorio independiente.** `terraform.tfstate` y su copia de seguridad pueden contener contraseñas y bytes aleatorios en texto claro. La marca `sensitive` oculta el valor en la salida del CLI. No cifra el archivo.

## Inicio rápido

Necesitas [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28), Clang 16 o posterior, Git, Make, `/usr/bin/curl` y `/usr/bin/uname`. Desde la raíz de esta versión del proyecto ejecuta lo siguiente.

```sh
blood pkg fetch
make build
cd examples/all
../../btofu init
../../btofu schema
../../btofu validate
../../btofu plan
../../btofu apply
../../btofu plan
```

[El ejemplo completo](examples/all/main.tf) crea diez recursos locales. El primer plan anuncia diez altas. El segundo debe mostrar `No changes`. Para empezar con un recurso puedes usar [el ejemplo de random_pet](examples/random_pet/main.tf).

```sh
# Ver los nombres de las llamadas al proveedor
BTOFU_TRACE=1 ../../btofu plan

# Eliminar los recursos del ejemplo en orden inverso
../../btofu destroy --yes
```

## Recursos y dependencias

| Tipos gestionados | Consultas que cubre el ejemplo |
| --- | --- |
| `random_bytes`, `random_password` | Datos sensibles y contraseña con salida protegida |
| `random_id`, `random_integer`, `random_pet` | Referencias en mapas, interpolación y valores numéricos |
| `random_shuffle`, `random_string` | Listas, límites y selección de caracteres |
| `random_uuid`, `random_uuid4`, `random_uuid7` | Identificadores y valores usados como `keepers` |

BloodTofu admite varios archivos `.tf` o `.tofu` en la raíz, bloques `resource` y `output`, literales, listas, mapas, referencias directas `tipo.nombre.atributo`, interpolación de referencias y `depends_on`. Los tipos, atributos obligatorios, valores calculados y marcas de sensibilidad se leen del esquema del proveedor.

```hcl
resource "random_pet" "label" {
  prefix = "demo-${random_id.tag.hex}"
}

resource "random_id" "tag" {
  byte_length = 4
}

resource "random_uuid7" "after" {
  depends_on = [random_pet.label]
}
```

Aunque `label` aparece primero, el motor crea `tag`, después `label` y finalmente `after`. Los ciclos, las referencias inexistentes y las salidas sensibles sin `sensitive = true` detienen la operación. La destrucción usa las dependencias guardadas en el estado.

## Comandos

| Comando | Comportamiento |
| --- | --- |
| `init` | Consulta el registro de OpenTofu, descarga la versión fijada y verifica el ZIP. |
| `schema` | Muestra los tipos anunciados por el proveedor. |
| `validate` | Comprueba el grafo y valida ante el proveedor los valores disponibles. |
| `plan` | Lee el estado y consulta al proveedor. No escribe estado. |
| `apply` | Recalcula el plan y crea los recursos pendientes. Guarda un punto de recuperación después de cada alta. |
| `destroy --yes` | Elimina los recursos gestionados y conserva el estado vacío con su linaje. |
| `migrate-state` | Convierte el estado local de 0.1.0 sin sobrescribir el original. |

Una línea `Deferred` indica que el valor de entrada depende de un recurso que aún no existe. En ese caso, la validación completa y el plan de ese recurso se ejecutan durante `apply`, cuando ya se conoce el valor. Si falla un paso posterior, se conserva lo que se completó.

## Interoperabilidad con OpenTofu

La prueba cruzada en macOS arm64 con OpenTofu 1.13.14 y el proveedor 3.9.1 cubre la lectura y escritura del formato JSON local v4, desde ambas herramientas. Incluye planes sin cambios, conservación de atributos e identidad, adición de un recurso y destrucción. En el directorio de prueba creado por BloodTofu puedes comprobar el resultado con estos comandos.

```sh
tofu init
tofu plan -detailed-exitcode
```

El código de salida esperado es 0. En sentido inverso usa la misma configuración con `tofu apply`, seguido de `btofu init` y `btofu plan`. Guarda una copia independiente antes de experimentar. Evita ejecutar ambos motores simultáneamente.

- El archivo es `terraform.tfstate`. Se conservan el linaje, el número de serie, las versiones de esquema, las salidas, los campos privados del proveedor y los metadatos de los recursos existentes. Cada escritura incrementa la serie. Un plan sin cambios deja intacto el archivo.
- BloodTofu bloquea otras ejecuciones de BloodTofu, comprueba el indicador de bloqueo de OpenTofu y vuelve a leer el estado antes de sustituirlo. La primera modificación de un estado preexistente crea `terraform.tfstate.backup`. La escritura usa un archivo temporal y renombrado atómico.
- Solo se admiten instancias simples en el módulo raíz, el proveedor predeterminado del registro de OpenTofu, su esquema actual y el espacio de trabajo local predeterminado. Se rechazan estados incompatibles, configuraciones de otros proveedores y recursos guardados sin declaración.
- Quedan fuera los módulos, variables, funciones, índices, `count`, `for_each`, alias, backends remotos, estados cifrados, planes guardados y sustitución automática. Los archivos se leen juntos y las declaraciones duplicadas se rechazan. Usa extensiones y nombres sin solapamientos.
- Si un cambio requiere reemplazar un recurso, el motor se detiene. `destroy --yes` afecta al conjunto completo. No lo uses para sustituir un único recurso de un conjunto que quieras conservar.

### Migrar desde 0.1.0

Conserva la configuración original de un solo `random_pet` y su archivo `.bloodtofu/state.json`. En ese directorio ejecuta la versión 0.2.0.

```sh
btofu init
btofu migrate-state
btofu plan
```

La migración verifica que el recurso coincide con la configuración, mantiene su nombre generado e impide sobrescribir un `terraform.tfstate` existente. Añade otros recursos después de comprobar el plan.

## Implementación y pruebas

[El cliente](registry.blood) usa el [registro de proveedores de OpenTofu](https://opentofu.org/docs/internals/provider-registry-protocol/), curl para HTTPS y un SHA-256 fijado por plataforma. [El transporte](transport.blood) valida el proceso del otro extremo de un socket Unix. [El cliente tfplugin5](provider.blood) intercambia mensajes Protobuf y valores MessagePack según el [protocolo del proveedor](https://github.com/opentofu/opentofu/blob/v1.12.0/docs/plugin-protocol/tfplugin5.8.proto). [El grafo](graph.blood), [el motor](engine.blood) y [el estado](state.blood) están escritos en Blood.

Los hashes proceden de la [lista firmada de la versión 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/download/v3.9.1/terraform-provider-random_3.9.1_SHA256SUMS). Al preparar esta versión se verificó la firma con la clave de proveedores de OpenTofu `E3E6 E43D 84CB 852E ADB0 051D 0C0A F313 E5FD 9F80`. El CLI usa esos hashes fijados y no requiere GnuPG.

Desde la raíz del proyecto puedes repetir las comprobaciones. La integración usa `jq`, acceso HTTPS, permisos de ejecución en `/tmp` y sockets Unix locales. Las pruebas crean sus propios directorios temporales y no requieren una cuenta de nube.

```sh
make check
make integration
make interop
```

[La integración](tests/integration.sh) prueba los diez recursos, la idempotencia, el orden, la privacidad de la salida y los fallos de integridad. [La prueba cruzada](tests/interop.sh) busca `tofu` en el PATH o en la variable `TOFU`. Para incluir la migración real, define `BTOFU_V1` con la ruta absoluta del binario 0.1.0.

Las pruebas se realizaron en macOS con Apple Silicon. Hay hashes para Linux x86_64 y arm64 y para macOS x86_64, pendientes de validación. Blood sigue en fase prealfa. Evita el uso en producción.
