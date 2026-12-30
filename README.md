# BloodTofu 0.3.0

BloodTofu es un motor experimental de infraestructura como código escrito en [Blood](https://github.com/anomalyco/blood). Su CLI, `btofu`, gestiona los diez tipos de recurso de [`hashicorp/random` 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/tag/v3.9.1), resuelve dependencias entre ellos y comparte el estado local con OpenTofu.

La versión 0.3.0 incorpora variables tipadas, módulos locales, funciones y repetición de recursos y módulos con `count` y `for_each`. [Ver el ejemplo de nueve instancias](examples/fleet/main.tf).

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

## Variables, módulos y repetición

[El ejemplo de grupos](examples/fleet/main.tf) crea nueve instancias. Los módulos [pool](examples/fleet/pool/main.tf) generan tres nombres entre dos regiones. Los módulos [id](examples/fleet/id/main.tf) generan dos identificadores que se usan como prefijos de dos réplicas. Hay además dos nombres con una clave por zona.

Desde la raíz del proyecto, con el binario compilado, prueba primero los valores predeterminados.

```sh
cd examples/fleet
../../btofu init
../../btofu validate
../../btofu plan
../../btofu apply
../../btofu plan
```

Para aumentar un grupo en una instancia, ejecuta los dos comandos con los mismos valores. Las opciones de la línea de comandos solo se aplican a una ejecución.

```sh
../../btofu plan  -var 'sizes={east=3,west=1}'
../../btofu apply -var 'sizes={east=3,west=1}'
```

Volver a los valores predeterminados reduce el grupo. Comprueba en el plan que la única baja sea `module.pool["east"].random_pet.member[2]` y confírmala si quieres eliminarla.

```sh
../../btofu plan
../../btofu apply --yes
```

### Entradas y salidas

Cada módulo declara sus variables. El padre pasa los argumentos al hijo y usa sus salidas mediante `module.nombre.salida`. Los orígenes se resuelven desde el directorio del módulo que hace la llamada. Se admiten rutas locales literales que empiezan por `./` o `../`.

```hcl
variable "sizes" {
  type    = map(number)
  default = { east = 2, west = 1 }
}

module "pool" {
  source   = "./pool"
  for_each = var.sizes
  prefix   = lower(each.key)
  size     = each.value
}

output "first" {
  value = module.pool["east"].names[0]
}
```

Se admiten `string`, `bool`, `number` entero de 64 bits, `any`, `list(T)`, `map(T)` y `set(string)`. Puedes indicar `description`, `default`, `nullable` y `sensitive`. Si falta una entrada obligatoria, el CLI se detiene. Para las variables del módulo raíz se aplica este orden de menor a mayor prioridad.

1. El valor `default`.
2. La variable de entorno `TF_VAR_nombre`.
3. `terraform.tfvars` y después `terraform.tfvars.json`.
4. Los archivos `*.auto.tfvars` y `*.auto.tfvars.json` en orden lexicográfico.
5. Los argumentos `-var nombre=valor` y `-var-file ruta` en el orden en que se pasan. También se aceptan `-var=nombre=valor` y `-var-file=ruta`.

Usa texto para cadenas y expresiones literales para las entradas estructuradas, por ejemplo `-var 'zones=["a","b","c"]'`. Los archivos JSON deben contener un objeto. Declara las salidas derivadas de variables o atributos sensibles con `sensitive = true`. Evita pasar secretos en argumentos que puedan quedar en el historial del shell.

### Direcciones y expresiones

- `count` requiere un entero no negativo. Las instancias empiezan en `[0]` y exponen `count.index`. Puedes usar `count = var.enabled ? 1 : 0` y reunir los atributos con `random_pet.member[*].id`.
- `for_each` acepta mapas o conjuntos de cadenas. Para usar una lista, conviértela con `toset`. Cada instancia tiene `each.key` y `each.value`. En un conjunto los dos coinciden. El orden de las claves de un mapa no altera las direcciones.
- Cada bloque `resource` o `module` puede usar una de las dos formas de repetición. Las cantidades y claves se calculan antes de crear recursos y deben ser conocidas y públicas. Los resultados del proveedor se pueden usar como argumentos de otros recursos.
- Las referencias generan dependencias entre instancias. `depends_on = [module.pool]` espera al conjunto completo. Las bajas siguen el orden inverso de las dependencias guardadas.
- Se aceptan índices, interpolaciones, suma de enteros y condiciones booleanas. El intérprete implementa las siguientes funciones.

| Grupo | Funciones |
| --- | --- |
| Cadenas | `upper`, `lower`, `trimspace`, `replace` literal, `format`, `split`, `join` |
| Colecciones | `length`, `keys`, `values`, `sort`, `distinct`, `contains`, `element`, `lookup`, `concat`, `merge` |
| Conversión y sensibilidad | `toset`, `tolist`, `tostring`, `tonumber`, `tobool`, `sensitive` |
| Números | `min`, `max` |

`format` admite `%s`, `%d`, `%v` escalar, `%%` y anchos como `%02d`. El ejemplo usa `format("%s-%02d", var.prefix, count.index + 1)`.

## Recursos y dependencias

| Tipos gestionados | Consultas que cubre el ejemplo |
| --- | --- |
| `random_bytes`, `random_password` | Datos sensibles y contraseña con salida protegida |
| `random_id`, `random_integer`, `random_pet` | Referencias en mapas, interpolación y valores numéricos |
| `random_shuffle`, `random_string` | Listas, límites y selección de caracteres |
| `random_uuid`, `random_uuid4`, `random_uuid7` | Identificadores y valores usados como `keepers` |

BloodTofu admite varios archivos `.tf` o `.tofu` por módulo, bloques `variable`, `module`, `resource` y `output`, literales, listas, mapas, referencias directas `tipo.nombre.atributo`, interpolación de referencias y `depends_on`. Los tipos, atributos obligatorios, valores calculados y marcas de sensibilidad se leen del esquema del proveedor.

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
| `apply --yes` | Autoriza también las bajas por reducción de `count` o retirada de claves de `for_each`. Guarda el estado después de cada baja. |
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
- Las instancias se agrupan por módulo, tipo y nombre. El campo `index_key` conserva el índice numérico o la clave de cadena. El campo `module` identifica la instancia del módulo. En las dependencias del formato v4 se guardan las direcciones de los bloques sin índices.

### Límites de esta versión

- El intérprete cubre el subconjunto de HCL descrito arriba. Quedan fuera los módulos remotos, `locals`, expresiones `for`, funciones de usuario, tipos `object` y `tuple` en declaraciones, números fraccionarios y conversiones generales entre colecciones heterogéneas. Usa `[*]` sobre bloques con `count`. Para `for_each`, selecciona la instancia por clave.
- Se admiten hasta 16 niveles contando la raíz, 4096 instancias de recursos y 4096 instancias de módulos. Cada archivo de configuración puede ocupar hasta 256 KiB y cada archivo de entradas hasta 1 MiB. El estado tiene un límite de 16 MiB. Los archivos de cada directorio se leen juntos. Las declaraciones duplicadas se rechazan.
- Solo se admite el proveedor predeterminado del registro de OpenTofu con el esquema indicado y el espacio de trabajo local predeterminado. Quedan fuera alias, backends remotos, estados cifrados y planes guardados. Se rechazan recursos guardados cuya declaración haya desaparecido. Para reducir un conjunto conserva el bloque y modifica sus claves o su cantidad.
- Si un cambio requiere reemplazar un recurso, el motor se detiene. `destroy --yes` afecta al conjunto completo. No lo uses para sustituir un único recurso de un conjunto que quieras conservar.

### Actualizar una instalación anterior

Con 0.2.0 ya tienes el formato v4. Mantén la configuración y ejecuta `btofu plan` con el binario nuevo antes de introducir cambios. No necesitas una conversión.

#### Migrar desde 0.1.0

Conserva la configuración original de un solo `random_pet` y su archivo `.bloodtofu/state.json`. En ese directorio ejecuta la versión 0.3.0.

```sh
btofu init
btofu migrate-state
btofu plan
```

La migración verifica que el recurso coincide con la configuración, mantiene su nombre generado e impide sobrescribir un `terraform.tfstate` existente. Añade otros recursos después de comprobar el plan.

## Implementación y pruebas

[El cliente](registry.blood) usa el [registro de proveedores de OpenTofu](https://opentofu.org/docs/internals/provider-registry-protocol/), curl para HTTPS y un SHA-256 fijado por plataforma. [El transporte](transport.blood) valida el proceso del otro extremo de un socket Unix. [El cliente tfplugin5](provider.blood) intercambia mensajes Protobuf y valores MessagePack según el [protocolo del proveedor](https://github.com/opentofu/opentofu/blob/v1.12.0/docs/plugin-protocol/tfplugin5.8.proto). [Los módulos](modules.blood), [las expresiones](bind.blood), [las funciones](functions.blood), [el grafo](graph.blood), [el motor](engine.blood) y [el estado](state.blood) están escritos en Blood.

Los hashes proceden de la [lista firmada de la versión 3.9.1](https://github.com/opentofu/terraform-provider-random/releases/download/v3.9.1/terraform-provider-random_3.9.1_SHA256SUMS). Al preparar esta versión se verificó la firma con la clave de proveedores de OpenTofu `E3E6 E43D 84CB 852E ADB0 051D 0C0A F313 E5FD 9F80`. El CLI usa esos hashes fijados y no requiere GnuPG.

Desde la raíz del proyecto puedes repetir las comprobaciones. La integración usa `jq`, acceso HTTPS, permisos de ejecución en `/tmp` y sockets Unix locales. Las pruebas crean sus propios directorios temporales y no requieren una cuenta de nube.

```sh
make check
make integration
make interop
make language
```

[La integración](tests/integration.sh) prueba los diez recursos, la idempotencia, el orden, la privacidad de la salida y los fallos de integridad. [La prueba cruzada](tests/interop.sh) busca `tofu` en el PATH o en la variable `TOFU`. Para incluir la migración real, define `BTOFU_V1` con la ruta absoluta del binario 0.1.0.

[La prueba de lenguaje](tests/language.sh) compara el ejemplo de grupos con OpenTofu en ambos sentidos, comprueba los tipos de las salidas y verifica que se mantienen los valores de las instancias al crecer y reducir los grupos. También prueba la prioridad de las entradas y la ocultación de secretos. Acepta `TOFU` y, de forma opcional, `BTOFU_V2` con la ruta absoluta al binario 0.2.0 para verificar un estado de la versión anterior.

Las pruebas se realizaron en macOS con Apple Silicon. Hay hashes para Linux x86_64 y arm64 y para macOS x86_64, pendientes de validación. Blood sigue en fase prealfa. Evita el uso en producción.
