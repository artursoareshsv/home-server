# Organização dos dispositivos

Estado aplicado em 2026-11-13, com o aquecimento migrado para HomeKit local em
2026-11-17 e o grupo da Sala em 2026-11-18. Backup dos registros anteriores em
`backups/ha-registry-20261113-152611/`.

## Estrutura

- **Piso Térreo** (único piso)
- **Áreas:** Sala de Estar, Sala de Jantar, Cozinha, Quarto, Banheiro,
  Escritório, Corredor, Geral, Externa, Água Quente, Telhado.

| Área | Uso |
| --- | --- |
| Sala de Estar | luz principal, aquecimento (3 válvulas), PlayStation |
| Sala de Jantar | 3 luzes da mesa |
| Cozinha | luz, spots, máquina de lavar louça |
| Quarto | luz, ventilador, aquecimento |
| Banheiro | aquecimento |
| Escritório | aquecimento |
| Corredor | sensor de movimento |
| Externa | câmera do quintal, portas, campainha |
| Geral | infraestrutura: roteador, base Eufy, conta Eufy, aspiradores, ponte Tado e aquecimento central |
| Água Quente | zona de água quente do Tado |
| Telhado | gateway e inversores solares |

## Convenção de nomes

- **Áreas e dispositivos em português.**
- Padrão `Função do Ambiente`: *Luz da Cozinha*, *Spot da Cozinha 1*,
  *Aquecimento do Quarto*, *Ventilador do Quarto*, *Câmera do Quintal*.
- Nomes próprios são mantidos: *Jarvis*, *Stuart*.
- Os `entity_id` existentes foram mantidos (ex.: `light.sala`,
  `sensor.home_outdoor_temperature`). O aquecimento passou a usar entidades
  locais novas (`climate.aquecimento_*`); as entidades equivalentes da nuvem
  Tado foram **desativadas**, não apagadas, para não haver nomes repetidos nem
  duas formas de controlar a mesma válvula. A Alexa usa o *friendly name*,
  portanto renomear o dispositivo não quebra automações nem dashboards.

## Etiquetas (labels)

| Label | Dispositivos |
| --- | --- |
| `energia` | gateway + 12 inversores |
| `seguranca` | câmera, portas, campainha, sensor, base e conta Eufy |
| `clima` | todas as zonas, ponte e válvulas Tado |
| `infraestrutura` | roteador, Jarvis, Jarvis Dock, Backup, adaptador Bluetooth |

## Aquecimento Tado (local)

O aquecimento é controlado pela integração **HomeKit Device** já emparelhada com
a ponte Tado (`3b:32:9f:1e:12:ce`), sem passar pela API da nuvem. Cada válvula é
um dispositivo próprio, com uma entidade `climate.aquecimento_*`:

| Área | Dispositivo | Serial | Entidade |
| --- | --- | --- | --- |
| Geral | Aquecimento Central | RU1598312960 | `climate.aquecimento_central` |
| Sala de Estar | Aquecimento da Sala 1 | VA0859592704 | `climate.aquecimento_sala_1` |
| Sala de Estar | Aquecimento da Sala 2 | VA1238521856 | `climate.aquecimento_sala_2` |
| Sala de Estar | Aquecimento da Sala 3 | VA3922810880 | `climate.aquecimento_sala_3` |
| Escritório | Aquecimento do Escritório | VA0416438272 | `climate.aquecimento_escritorio` |
| Quarto | Aquecimento do Quarto | VA2366394368 | `climate.aquecimento_quarto` |
| Banheiro | Aquecimento do Banheiro | VA1980583936 | `climate.aquecimento_banheiro` |

- As três válvulas da Sala de Estar estão agregadas no termostato
  `climate.aquecimento_sala` (Template climate): a temperatura atual é a média
  das três, o alvo é aplicado às três e o estado é `heat` quando alguma está a
  aquecer. As válvulas individuais continuam disponíveis.
- A ponte HomeKit do Home Assistant (**HASS Bridge**) expõe esse grupo à app
  Apple Home; as três válvulas da Sala foram excluídas do bridge para não haver
  termostatos duplicados.
- O HomeKit expõe apenas `off`/`heat` e a temperatura alvo (5–25 °C), além da
  temperatura e humidade atuais. Não expõe horários, presets, geofencing nem a
  água quente.
- Os sensores `sensor.temperatura_*` / `sensor.humidade_*`, os botões *Identify*
  e os seletores de unidade foram desativados; os valores continuam disponíveis
  nos atributos `current_temperature` e `current_humidity` do termostato.
- A nuvem Tado ficou só com água quente, tempo, presença e diagnóstico
  (bateria/ligação). As entidades de aquecimento duplicadas dessa integração
  foram desativadas, para não haver dois caminhos de controlo da mesma válvula.
- O polling automático da nuvem está desligado (`pref_disable_polling`) e a
  atualização é feita pela automação *Tado – atualizar nuvem (2 h)* — ver
  `dashboard-casa.md`.
- A ponte HomeKit aceita um único controlador; como o Home Assistant já é esse
  controlador, a app Apple Home não pode controlar o Tado em simultâneo.

## Pendências

1. **Entrada `tuya` em "ignorado".** É uma descoberta ignorada de propósito;
   mantida para evitar que o dispositivo seja descoberto repetidamente.
2. **Idioma das entidades.** O idioma do Home Assistant continua em inglês, então
   sensores aparecem como *Aquecimento do Quarto Temperature*. Para traduzir os
   nomes gerados pelas integrações, mude o idioma do perfil para `pt-BR`
   (**Perfil → Idioma**); isso não altera os nomes dados acima.
3. **Quota da API Tado.** O limite diário é de 1000 chamadas e cada atualização
   completa custa 15. Até o código do HA/PyTado tratar o HTTP 429 com corpo
   vazio (hoje rebenta em `KeyError: 'homes'`), a mitigação é o polling
   desligado + automação, como descrito acima.

## Como reaplicar

O script usado está em `/tmp/opencode/organize_ha.py` (temporário). Para repetir
o processo com o container parado:

```bash
cd /home/artur/workspace/home-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml stop homeassistant
docker run --rm --user 0 \
  -v /media/artur/STORAGE/data/config/homeassistant:/config \
  -v /tmp/opencode/organize_ha.py:/organize_ha.py:ro \
  --entrypoint python ghcr.io/home-assistant/home-assistant:2026.11.1 \
  /organize_ha.py /config
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml start homeassistant
```