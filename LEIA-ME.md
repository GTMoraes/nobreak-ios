# App "Nobreak" (iPhone)

Mostra o nobreak KP-594 lido pelo ESP32-C6: entrada, consumo, bateria, saída na bateria, gráfico e
eventos. SwiftUI com o visual do app Rede (vidro do iOS 26), CoreBluetooth e Swift Charts, sem
dependências. iOS 26 ou mais novo, só iPhone. Instalação pelo AltStore (IPA sem assinatura, gerado no
GitHub Actions).

- **Painel:** situação (na rede, na bateria há quanto tempo, sem resposta, sobrecarga, rede baixa ou
  alta), tensão de entrada grande com a faixa de 191 a 233 V, frequência, bateria em % com a autonomia
  e "recarregando" (1.2, com o firmware 1.0.4; antes, a tensão do banco), consumo em W ("até ~200 W"
  quando o nobreak não consegue medir) com a % do nobreak, saída do inversor na bateria, últimos
  eventos.
- **Gráfico:** 1 h, 6 h, 24 h, 48 h ou 7 d, um registro por minuto: entrada (mínima, média e máxima do
  minuto, com o limite de baixo tracejado), consumo e bateria, e os minutos na bateria em laranja.
- **Eventos:** todos, por dia, com filtro (energia, bateria, sobrecarga, rede, falha, comunicação,
  ESP32, teste). Os textos são os mesmos do Bark. O toque num evento abre o Log naquela hora.
- **Log (1.1):** o log permanente do ESP (firmware 1.0.2 em diante), guardado no iPhone: por dia (setas
  e calendário), por categoria (eventos, estado, nobreak, Wi-Fi, Worker, Bluetooth, comandos, ESP32) e
  busca por texto em todas as datas, sem maiúsculas e sem acentos. As linhas perto do evento aberto
  pelo Eventos ficam marcadas. Toque numa linha: o texto inteiro, copiar e "Ver o que aconteceu
  perto". O botão de compartilhar manda as linhas da tela em texto (para mim, por exemplo). Chega do
  Worker (a vida inteira) e, perto do nobreak, pelo Bluetooth (firmware 1.0.3: o que ainda não subiu,
  mesmo sem internet). Sincroniza com a aba aberta, a cada 30 s, e ao puxar para baixo.
- **Ajustes:** conexão, chave, Wi-Fi do nobreak (procura as redes pelo ESP), endereço do Worker,
  limites e calibração (fator da entrada, W em 100%, Ah das baterias e aviso de bateria (1.2),
  bateria crítica, sobrecarga, rede baixa e alta, intervalo), quais avisos o app dá, aviso de teste,
  janela de manutenção, reiniciar o ESP32.
- **1.2:** textos sem a palavra "carga" (o resumo de notificações do iPhone confundia com a bateria) e
  o evento novo "Bateria em 20%".

## Como ele conecta

- **Bluetooth primeiro**, no jeito do Adaptador: perto do nobreak, conecta em poucos segundos. Se a
  conexão cair, fica um pedido pendente e o iOS reconecta sozinho quando o ESP volta, também com o app
  em segundo plano.
- **Em segundo plano**, o app fica assinado só nos eventos (queda, volta, bateria crítica...): cada um
  acorda o app e vira um aviso do app. Fechar o app à força (deslizar para cima no seletor) para isso
  até abrir de novo. O Bark avisa sempre, de qualquer lugar.
- **Longe de casa**, com o app aberto e sem Bluetooth há 4 s, lê do Worker (`nobreak.frx9.com`) a cada
  3 s. O ESP manda ao Worker a cada 10 s na rede e a cada 2 s na bateria.
- **Comandos** que mudam alguma coisa vão assinados com a chave. De longe, só aviso de teste,
  reiniciar e limites (pela fila do Worker; o ESP busca em até 10 s). Wi-Fi, chave e janela de
  manutenção só de perto.
- Em casa, com o app em segundo plano, o mesmo evento chega duas vezes (app e Bark). Para ficar só com
  o Bark: Ajustes › Avisos › Avisos do app.

## Estrutura

```
app-ios/                          ← esta pasta é o repositório
├── project.yml                   XcodeGen: gera o .xcodeproj no GitHub Actions
├── App/
│   ├── NobreakApp.swift          entrada, abas, avisos com o app aberto
│   ├── Nobreak.swift             o estado do app: Bluetooth, internet, eventos, histórico, fila de comandos
│   ├── Bluetooth.swift           CoreBluetooth (pedido de conexão pendente, segundo plano)
│   ├── Internet.swift            o Worker: estado, eventos, histórico e a fila de comandos
│   ├── Protocolo.swift           formatos binários (os mesmos do firmware e do Worker) e assinatura
│   ├── Chaveiro.swift            a chave no Keychain e as preferências
│   ├── Avisos.swift              notificações do próprio app
│   ├── Textos.swift              títulos e detalhes dos eventos (os mesmos do Bark)
│   ├── Tema.swift                o visual do Rede e a formatação (vírgula decimal)
│   ├── PainelView.swift, GraficoView.swift, EventosView.swift, AjustesView.swift
│   ├── LogBanco.swift            o log no iPhone (SQLite do iOS): guardar, por dia, busca
│   ├── LogNobreak.swift          sincroniza o log (Bluetooth e Worker)
│   ├── LogView.swift             a aba Log
│   ├── BuildInfo.swift           reescrito pelo workflow (build e commit no rodapé)
│   └── Assets.xcassets           ícone (desenho original, gerado por ferramentas/icone.py)
├── PARA-A-PASTA-.github-workflows/build-ipa.yml   → vai para .github/workflows/
├── .gitignore, .gitattributes
└── ferramentas/icone.py
```

Formatos e comandos em `..\PROTOCOLO.md`. O código foi escrito sem Mac: o primeiro build no GitHub
Actions é a primeira compilação de verdade. Se der erro, o log vem para mim (último item da tabela no
fim).

## Uma vez só

### GitHub

1. Crie o repositório **público** e vazio `GTMoraes/nobreak-ios` (sem README). Público tem minutos de
   macOS ilimitados, e não há segredo nenhum no código: a chave fica só no ESP, no Worker e no Keychain
   do iPhone.
2. No PowerShell:

```powershell
cd C:\claudin\gtm\2026\random\nobreak-esp32\app-ios
New-Item -ItemType Directory -Force .github\workflows | Out-Null
Move-Item -Force PARA-A-PASTA-.github-workflows\build-ipa.yml .github\workflows\build-ipa.yml
Remove-Item PARA-A-PASTA-.github-workflows
git init -b main
git add .
git status            # confira: nada de .env, build, .ipa ou .xcodeproj
git commit -m "Primeira versão do app Nobreak"
git remote add origin https://github.com/GTMoraes/nobreak-ios.git
git push -u origin main
```

3. GitHub › `nobreak-ios` › **Actions**: "Gerar o IPA (AltStore)" começa sozinho e leva uns 5 a 10 min.
   Verde: o resumo da execução traz o link para o AltStore, e o .ipa fica em **Releases**.

### Instalar pelo AltStore

No iPhone, no Safari, abra o link fixo (sempre o build mais novo):

```
altstore://install?url=https://github.com/GTMoraes/nobreak-ios/releases/latest/download/Nobreak.ipa
```

Se o Safari não abrir o `altstore://`: baixe o `Nobreak.ipa` em Releases pelo Safari e, no AltStore,
**My Apps › +** e escolha o arquivo em Downloads.

### Primeiro uso

1. Abra o app e permita o **Bluetooth** e as **notificações**.
2. Perto do nobreak, o Painel mostra "Pelo Bluetooth" em poucos segundos. Sem chave, o app já mostra
   tudo de perto; a chave serve para mandar comandos e para ler de longe.
3. **Chave** (Ajustes › Chave), a mesma do ESP e do Worker. Duas formas:
   - **Pelo botão da placa (mais simples):** aperte o botão **BOOT** da placa por 3 s (o LED pisca roxo),
     toque em **Gerar uma chave e mandar ao nobreak** e depois em **Copiar a chave**. No Safari do iPhone,
     dash.cloudflare.com › Workers & Pages › `nobreak` › Settings › Variables and Secrets › `CHAVE` ›
     editar, cole e salve (Deploy). Até colar, a leitura de longe e o Bark param; os eventos ficam
     guardados no ESP e chegam depois. Se passar de 5 min, o vigia manda um "sem notícia" no Bark.
   - **Colando a chave do passo 2 do `PASSO-A-PASSO.md`**, se ela estiver à mão no iPhone. Não muda nada
     no Worker.
4. **Ajustes › Avisos:** quais avisos o app dá. **Testar o aviso do app** confere as notificações, e
   **Aviso de teste pelo nobreak** faz o caminho inteiro (ESP, app e Bark).
5. **Ajustes › Chave › Copiar o link da página:** o endereço da página de longe, para abrir em qualquer
   navegador (ele guarda o acesso).

## Atualizar o app

Cada `git push` gera um build novo. Depois é só abrir o mesmo link do AltStore: ele atualiza o app e
mantém a chave, os eventos e o histórico.

```powershell
cd C:\claudin\gtm\2026\random\nobreak-esp32\app-ios
git add .
git commit -m "o que mudou"
git push
```

## Se algo não funcionar

| Sintoma | O que fazer |
|---|---|
| "Procurando o nobreak" sem fim | Bluetooth do iPhone ligado e permitido (Ajustes do iPhone › Nobreak); o ESP aceita duas conexões ao mesmo tempo; Ajustes › Conexão › **Esquecer este nobreak** (para placa trocada) |
| "O Worker não aceitou a chave" | a chave do app é diferente da `CHAVE` do Worker |
| "assinatura errada" ao mandar um comando | a chave do app é diferente da do ESP (`chave` no monitor USB mostra a do ESP) |
| "comando repetido" | relógio do iPhone atrasado: o ESP só aceita comandos com número crescente |
| Avisos do app não chegam | app fechado à força, Foco ou Não Perturbe, ou notificações desligadas em Ajustes do iPhone › Nobreak |
| AltStore recusa instalar | com Apple ID gratuito, o AltStore só mantém 3 apps ativos e renova a cada 7 dias |
| Log vazio, "O Worker ainda não tem o log" | cole o `worker.js` do 1.0.2 (ou mais novo) no painel da Cloudflare |
| Log: "O firmware da placa é anterior ao 1.0.3" | grave o 1.0.3 na placa (pelo Bluetooth só a partir dele; o Worker continua mandando tudo) |
| **Build vermelho** no Actions | abra a execução › passo **Resumo dos erros**, ou baixe o artefato `logs` e salve o `xcodebuild.log` em `app-ios\logs\` (essa pasta não sobe ao GitHub); me avise que eu leio de lá |
