# Dashboard "Casa"

Estado aplicado em 2026-11-18. Substitui o painel Lovelace automático, que foi
removido (`.storage/lovelace` vazio). O dashboard vive em `.storage/lovelace.casa`.

## Estrutura

Dashboard `casa` (título **Casa**, ícone `mdi:home`, visível na barra lateral),
definido como painel por omissão (`default_panel`), pelo que `/` abre diretamente
neste dashboard.

| Vista | Caminho | Conteúdo |
| --- | --- | --- |
| Início | `/casa/home` | Resumo em markdown, previsão do tempo, climatização, iluminação, aspiradores, segurança, cozinha e energia |
| Clima | `/casa/clima` | 5 termostatos locais (HomeKit), com a Sala agregada num só cartão, água quente via nuvem Tado e humidade por ambiente |
| Energia | `/casa/energia` | Produção solar (agora/hoje/7 dias/total), gráfico diário e 12 inversores |

Cada vista usa o tipo `sections`, com cartões `tile` para entidades simples e
grelhas de 2 colunas para conjuntos (luzes, sensores, câmaras).

## Painel Home (gerado)

O painel `home` (`/home/overview`) foi personalizado em
`.storage/frontend.system_data`:

- **Favoritos:** 9 luzes, lava-louças, Jarvis e alarme.
- **Atalhos:** Painel completo, Clima, Energia, Segurança.
- **Boas-vindas e sugestões:** ocultas.
- **Segurança:** alarme da base Eufy como `alert`; portas da frente e do quintal
  como `warning`.

## Notas

- As câmaras Eufy aparecem como `tile`: o proxy de snapshot devolve HTTP 500, por
  isso não há pré-visualização ao vivo. Tocar abre o `more-info`.
- Os cartões `camera` foram substituídos por `tile` porque o tipo `camera` foi
  removido deste frontend.
- O aquecimento da Sala de Estar aparece num único cartão
  (`climate.aquecimento_sala`), que agrega as três válvulas; as válvulas
  individuais continuam disponíveis como entidades, mas já não estão no painel.
- A ponte **HASS Bridge** expõe apenas esse grupo à app Apple Home; as três
  válvulas da Sala foram excluídas do bridge para não duplicar o termostato.
- O aquecimento é controlado **localmente** pelos termostatos HomeKit
  (`climate.aquecimento_*`), sem consumir a quota da API Tado. A temperatura e a
  humidade de cada carta vêm dos atributos `current_temperature` e
  `current_humidity` do próprio termostato; os sensores duplicados por
  dispositivo estão desativados.
- A **água quente** continua na nuvem Tado (`water_heater.hot_water_hot_water`),
  tal como o tempo e a presença. Se a nuvem estiver limitada pela quota diária, o
  cartão de água quente fica `unavailable` e o aviso no topo da vista Clima
  explica que o aquecimento local continua a funcionar.
- O resumo de temperatura por ambiente (`CLIMATE_HOME`) calcula a média das
  válvulas de cada sala; o alvo apresentado é o da primeira válvula com valor.
- A nuvem Tado **deixou de fazer polling automático**. A automação
  *Tado – atualizar nuvem (2 h)* atualiza água quente, tempo e presença a cada
  2 h — e de hora a hora enquanto a água quente estiver `unavailable`. A quota é
  de **1000 chamadas/dia** e cada atualização custa 15 (9 + 6 zonas), pelo que
  este esquema usa ≈180/dia e deixa margem para comandos manuais.
- O gráfico solar usa `stat_types: ["state"]`; esta integração não expõe `max`.
- Nomes de apresentação nos cartões podem ser mais curtos que os nomes dos
  dispositivos (ex.: *Spot Cozinha 1*), sem alterar `entity_id` nem a Alexa.
