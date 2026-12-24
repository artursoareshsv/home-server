# Automações

Estado aplicado em 2026-11-17. O ficheiro de origem é `config/automations.yaml`
no repositório e a cópia ativa em
`/media/artur/STORAGE/data/config/homeassistant/automations.yaml`.

## O que está automatizado

| Automação | Gatilho | Ação |
| --- | --- | --- |
| Corredor – luz noturna ao detetar movimento | Movimento no corredor, com o sol abaixo do horizonte e a luz da escada apagada | Liga `light.escada` a 15% |
| Corredor – desligar luz noturna após 2 minutos | Sem movimento durante 2 minutos e luz da escada em brilho noturno (≤ 60/255) | Desliga `light.escada` |
| Campainha – notificar toque | Evento `ring` da campainha | Notificação no iPhone |
| Campainha – notificar pessoa detetada | Evento `person` da campainha | Notificação no iPhone, no máximo a cada 5 minutos |
| Portas – avisar se ficarem abertas 5 minutos | Porta da frente ou do quintal aberta durante 5 minutos | Notificação com o nome da porta |
| Lava-louças – avisar quando terminar | `sensor.kitchen_dishwasher_operation_state` passa a `finished` | Notificação para esvaziar |
| Lava-louças – avisar em caso de erro | Estado da máquina passa a `error` | Notificação para ver a app Home Connect |
| Aspiradores – avisar em caso de erro | Jarvis ou Stuart passam a `error` | Notificação com o nome do aspirador |
| Sensores – avisar bateria fraca | Sensor de porta ou de movimento com bateria fraca | Notificação com o nome do sensor |
| Alarme – notificar disparo | Alarme da base Eufy passa a `triggered` | Notificação de alarme disparado |

As automações existentes foram mantidas:

- *Ligar entrada quando abrir a porta da frente* (luz de entrada a 5%).
- *Tado – atualizar nuvem (2 h)* (água quente, tempo e presença).

## O que ficou de fora de propósito

- **Temperaturas:** os termostatos continuam manuais. A automação de horários e
  de modo ausente fica para quando houver valores e horários definidos.
- **Presença:** só o iPhone do Artur tem device tracker. A Esther tem entidade
  `person` mas não tem app/device tracker, por isso o modo ausente poderia
  disparar com ela em casa.
- **Alarme e aspiradores:** não são armados nem iniciados automaticamente. O
  alarme só notifica quando dispara.

## Ajustes rápidos

| Parâmetro | Onde | Valor atual |
| --- | --- | --- |
| Brilho da luz noturna | `hall_night_light_on` | 15% |
| Tempo sem movimento para desligar | `hall_night_light_off` | 2 minutos |
| Limite de brilho para desligar | `hall_night_light_off` | 60/255 |
| Porta aberta demasiado tempo | `door_open_too_long` | 5 minutos |
| Intervalo entre avisos de pessoa | `doorbell_person_notification` | 5 minutos |
| Destino das notificações | todas | `notify.arturs_iphone_17_pro` |

O brilho de 15% aplica-se apenas quando a luz da escada está apagada. Se estiver
acesa manualmente, o movimento não a altera; a automatização de desligar só atua
com brilho igual ou inferior a 60/255.

## Notas

- As notificações usam `notify.send_message` com a entidade
  `notify.arturs_iphone_17_pro`. Se o telemóvel for registado de novo com outro
  nome, atualizar o `entity_id` nas automações.
- A campainha, o sensor de movimento e os sensores de porta vêm da integração
  Eufy, que é cloud. A latência e a disponibilidade dependem da nuvem Eufy.
- O `for: 00:05:00` da porta reinicia se a porta fechar e voltar a abrir, pelo que
  só notifica depois de 5 minutos consecutivos aberta.
- O backup do ficheiro anterior ficou em
  `local-backups/home-assistant/backups/automations-20261117-120650.yaml`.

## Como alterar

O caminho ativo é o que o container lê. Editar diretamente:

```bash
sudoedit /media/artur/STORAGE/data/config/homeassistant/automations.yaml
```

Validar e aplicar:

```bash
cd /home/artur/workspace/home-server
docker exec homeassistant python -m homeassistant --script check_config -c /config
docker restart homeassistant
```

Também é possível editar pela UI em **Configurações → Automações**, mas nesse
caso o ficheiro ativo e a cópia no repositório ficam diferentes.
