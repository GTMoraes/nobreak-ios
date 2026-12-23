# App "Nobreak" (iPhone)

Mostra o nobreak KP-594 lido pelo ESP32-C6: entrada, consumo, bateria, saída na bateria, gráfico e
eventos. SwiftUI com o visual do app Rede (vidro do iOS 26) e CoreBluetooth, sem
dependências. iOS 26 ou mais novo, só iPhone. Desde o 1.3, duas instalações saem do mesmo build no
GitHub Actions: pelo **link assinado** (assinado pela sua conta paga, com o push da Atividade ao Vivo;
desde o 1.4 ele avisa e se atualiza) e pelo **AltStore** (IPA sem assinatura, sem push).

- **Painel:** situação (na rede, na bateria há quanto tempo, sem resposta, sobrecarga, rede baixa ou
  alta), tensão de entrada grande com a faixa de 191 a 233 V, frequência, bateria em % com a autonomia
  e "recarregando" (1.2, com o firmware 1.0.4; antes, a tensão do banco), consumo em W ("até ~200 W"
  quando o nobreak não consegue medir) com a % do nobreak, saída do inversor na bateria, últimos
  eventos.
- **Gráfico:** 1 h, 6 h, 24 h, 48 h ou 7 d, um registro por minuto: entrada (mínima, média e máxima do
  minuto, com o limite de baixo tracejado), consumo e bateria, e o tempo na bateria em laranja. Desde o
  1.5, os três andam juntos: arrastar para os lados percorre as horas (até 7 dias atrás, o que o iPhone
  guarda), a pinça dá zoom (de 10 min a 7 dias na tela), o toque mostra os valores daquele minuto e
  **Agora** volta ao vivo. Embaixo, o resumo e os eventos do pedaço que está na tela.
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
  bateria crítica, sobrecarga, rede baixa e alta, intervalo), avisos do app, testes, janela de
  manutenção, reiniciar o ESP32.
- **1.2:** textos sem a palavra "carga" (o resumo de notificações do iPhone confundia com a bateria) e
  o evento novo "Bateria em 20%".
- **Atividade ao Vivo (1.3):** na queda de energia, a tela de bloqueio e a Ilha Dinâmica mostram há
  quanto tempo o nobreak está na bateria, a bateria em %, a autonomia, até que horas ela dura e o
  consumo; quando a energia volta, o resumo ("Ficou 6 min 27 s na bateria · bateria em 92%"), que some
  sozinho depois de 5 min (Ajustes). Quem começa e atualiza é o Worker, pelo push da Apple, com o app
  fechado e de qualquer lugar; perto do nobreak o app atualiza também pelo Bluetooth. Só no app do link
  assinado (o da AltStore não recebe push: nele a atividade só aparece com o app aberto). Ajustes ›
  Atividade ao Vivo: ligar e desligar, o tempo na tela, a situação e **Testar agora**.
- **1.3.1:** a Ilha Dinâmica expandida refeita, sem texto cortado: o título ganhou linha própria, com o
  tempo na bateria; a autonomia fica curta ("~1h12"); a linha de baixo saiu da curva dos cantos. Na ilha
  fechada, o relógio cabe também depois de 1 h.
- **1.4:** o app do link assinado avisa que há versão nova (faixa no alto e Bark) e abre a instalação, sem
  passar pelo Safari. Ver "Atualizar o app".
- **1.5:** o gráfico que arrasta e dá zoom (acima) e, no Painel, Bateria e Consumo do mesmo tamanho, com as
  mesmas linhas.
- **1.6:** os avisos que não são urgentes chegam pelo próprio Nobreak, por push, e saíram do Bark. Ver
  "Avisos".

## Avisos

Cada aviso vem por um caminho só (1.6, com o `worker.js` novo):

- **Pelo Bark, os urgentes:** queda, volta, bateria no limite e crítica, sobrecarga, falha interna e nobreak
  sem resposta. Tocam mesmo com o iPhone no silencioso, coisa que a Apple só libera para app com uma
  autorização especial.
- **Pelo Nobreak, os outros:** versão nova do app, sem notícia do monitor, tensão da rede baixa ou alta, o que
  voltou ao normal (sem som), ESP32 reiniciou e os testes. Chegam com o app fechado e de qualquer lugar. Em
  **Ajustes › Avisos do app** você liga e desliga cada grupo, vê a situação e testa os dois caminhos.
- **No Não Perturbe**, os do Nobreak só passam se você liberar o app em Ajustes do iPhone › Foco.
- **Se o push não puder sair** (app da AltStore, avisos bloqueados no iPhone, a Apple recusou), o aviso vai
  pelo Bark. **Se a internet cair**, perto do nobreak ele vem pelo Bluetooth, 20 s depois.

## Como ele conecta

- **Bluetooth primeiro**, no jeito do Adaptador: perto do nobreak, conecta em poucos segundos. Se a
  conexão cair, fica um pedido pendente e o iOS reconecta sozinho quando o ESP volta, também com o app
  em segundo plano.
- **Em segundo plano**, o app fica assinado só nos eventos (queda, volta, bateria crítica...): cada um
  acorda o app, que avisa se o Worker não souber dele em 20 s (a internet caiu). Fechar o app à força
  (deslizar para cima no seletor) para isso até abrir de novo; os avisos do Worker continuam chegando.
- **Longe de casa**, com o app aberto e sem Bluetooth há 4 s, lê do Worker (`nobreak.frx9.com`) a cada
  3 s. O ESP manda ao Worker a cada 10 s na rede e a cada 2 s na bateria.
- **Comandos** que mudam alguma coisa vão assinados com a chave. De longe, só aviso de teste,
  reiniciar e limites (pela fila do Worker; o ESP busca em até 10 s). Wi-Fi, chave e janela de
  manutenção só de perto.
- **Restauração do Bluetooth (1.3):** se o iOS encerrar o app para liberar memória, ele relança o app
  em segundo plano quando o ESP manda um evento, em vez de perder a conexão.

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
│   ├── AvisosPush.swift          os avisos pelo push do app (1.6): registro no Worker e testes
│   ├── Avisos.swift              a reserva pelo Bluetooth, para quando a internet cai
│   ├── Textos.swift              títulos e detalhes dos eventos (os mesmos do Bark)
│   ├── Tema.swift                o visual do Rede e a formatação (vírgula decimal)
│   ├── PainelView.swift, GraficoView.swift, EventosView.swift, AjustesView.swift
│   ├── JanelaGrafico.swift       a conta do gráfico (1.5): o pedaço na tela, os pontos, as escalas
│   ├── LogBanco.swift            o log no iPhone (SQLite do iOS): guardar, por dia, busca
│   ├── LogNobreak.swift          sincroniza o log (Bluetooth e Worker)
│   ├── LogView.swift             a aba Log
│   ├── AtividadeAoVivo.swift     a Atividade ao Vivo (1.3): códigos de push ao Worker, atualização local
│   ├── Atualizacao.swift         avisa e instala a versão nova (1.4); o mesmo arquivo do Estúdio
│   ├── BuildInfo.swift           reescrito pelo workflow (build e commit no rodapé)
│   └── Assets.xcassets           ícone (desenho original, gerado por ferramentas/icone.py)
├── Atividade/NobreakAtividade.swift   a extensão: tela de bloqueio e Ilha Dinâmica (1.3)
├── Compartilhado/NobreakAtributos.swift   o estado da atividade (o app, a extensão e o Worker)
├── Nobreak.entitlements          o push (aps-environment) do link assinado
├── .github/workflows/build-ipa.yml   o build (AltStore e link assinado); a ponte grava em
│                                 PARA-A-PASTA-.github-workflows/ e o Move-Item põe aqui
├── .github/workflows/reexecutar.yml   executa de novo quando o GitHub não tinha Mac livre
├── .gitignore, .gitattributes
└── ferramentas/                  icone.py; atualizacao.py (1.4): manda o app assinado para o GT-SRV e avisa.
                                  É o scripts/atualizacao.py do estudio-ios com um passo a mais (1.6): se o
                                  push do próprio app avisou, o Bark não sai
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
     editar, cole e salve (Deploy). Até colar, a leitura de longe e os avisos param; os eventos ficam
     guardados no ESP e chegam depois. Se passar de 5 min, o vigia manda um "sem notícia".
   - **Colando a chave do passo 2 do `PASSO-A-PASSO.md`**, se ela estiver à mão no iPhone. Não muda nada
     no Worker.
4. **Ajustes › Avisos do app:** a situação deve dizer **Prontos: chegam por aqui**. **Testar o aviso do app**
   manda um push, **Testar os urgentes** toca pelo Bark e **Aviso de teste pelo nobreak** faz o caminho todo
   (ESP, Worker e app).
5. **Ajustes › Chave › Copiar o link da página:** o endereço da página de longe, para abrir em qualquer
   navegador (ele guarda o acesso).

## Instalar pelo link assinado (1.3, com a Atividade ao Vivo)

Precisa dos passos do `..\PUSH-PASSO-A-PASSO.md` (o iPhone em Devices, os App IDs com o push, os
segredos no GitHub e na Cloudflare) e, desde o 1.4, do segredo `APPS_ENVIO`. A cada `git push` o
workflow gera também o app assinado pela sua conta (ad hoc: perfil com os iPhones registrados, que vale
1 ano; cada build renova).

O perfil leva dentro o UDID do iPhone. Por isso, desde o 1.4, o app assinado não vai para o Release, que
é público: vai para o MinIO do GT-SRV, num endereço secreto. Quem prepara o servidor (uma vez só, para
todos os apps) é o `scripts/preparar-apps.py` do repositório `estudio-ios`, que mostra o `APPS_ENVIO`. O
endereço antigo (nobreak.frx9.com/app) lia do Release e não serve mais.

Do zero (iPhone novo ou app apagado):

1. No WSL do GT-SRV, `python3 ~/apps-iphone/preparar-apps.py --ver` mostra a página de instalação do
   Nobreak. Abra no Safari do iPhone › **Instalar** › Instalar.
2. Ajustes › Chave: gere ou cole a chave (seção "Primeiro uso"). O app da AltStore é outro app para o
   iPhone: não divide o Keychain, e com os dois instalados cada evento avisa duas vezes.
3. Permita o Bluetooth e as notificações. Ajustes › Atividade ao Vivo deve dizer **Pronta**. Toque em
   **Testar agora** e bloqueie a tela: a atividade de teste aparece e some em ~1 min.

## Atualizar o app

```powershell
cd C:\claudin\gtm\2026\random\nobreak-esp32\app-ios
git add .
git commit -m "o que mudou"
git push
```

Em 10 a 15 min o **Nobreak** avisa (até o 1.5, quem avisa é o Bark). Toque no aviso: o app abre e o iPhone
pergunta se quer instalar. Sem o aviso dá no mesmo: ao abrir, o app confere e mostra a faixa "Atualização
disponível" (ou Ajustes › Sobre › **Procurar atualização**). A chave, os eventos e o histórico ficam.

- O iPhone sempre pergunta: nenhum app se atualiza calado.
- Depois da resposta o app se fecha, porque no iOS 26 a instalação fica parada com ele aberto. **Abra de
  novo quando o ícone terminar**: fechado, ele não ouve o Bluetooth (os avisos chegam do mesmo jeito).
- O da AltStore não tem isso: baixe o IPA de novo pelo link fixo.

## Se algo não funcionar

| Sintoma | O que fazer |
|---|---|
| "Procurando o nobreak" sem fim | Bluetooth do iPhone ligado e permitido (Ajustes do iPhone › Nobreak); o ESP aceita duas conexões ao mesmo tempo; Ajustes › Conexão › **Esquecer este nobreak** (para placa trocada) |
| "O Worker não aceitou a chave" | a chave do app é diferente da `CHAVE` do Worker |
| "assinatura errada" ao mandar um comando | a chave do app é diferente da do ESP (`chave` no monitor USB mostra a do ESP) |
| "comando repetido" | relógio do iPhone atrasado: o ESP só aceita comandos com número crescente |
| Avisos do app não chegam | Ajustes › Avisos do app › **Situação** diz o motivo, e **Testar o aviso do app** mostra a resposta da Apple. Se o teste chega e os outros não: Foco ou Não Perturbe (libere o Nobreak em Ajustes do iPhone › Foco) |
| Avisos do app: "O Worker ainda é o antigo" | cole o `worker.js` novo na Cloudflare; o app registra sozinho quando você abrir de novo |
| Os avisos menores continuam no Bark | o Worker não achou nenhum iPhone pronto: veja a **Situação**, como acima |
| AltStore recusa instalar | com Apple ID gratuito, o AltStore só mantém 3 apps ativos e renova a cada 7 dias |
| Log vazio, "O Worker ainda não tem o log" | cole o `worker.js` do 1.0.2 (ou mais novo) no painel da Cloudflare |
| Log: "O firmware da placa é anterior ao 1.0.3" | grave o 1.0.3 na placa (pelo Bluetooth só a partir dele; o Worker continua mandando tudo) |
| Atividade ao Vivo: "Sem push" | o app é o da AltStore: instale pelo link assinado (seção acima) |
| Atividade ao Vivo: "Desligadas no iPhone" | Ajustes do iPhone › Nobreak › Atividades ao Vivo (e Mais Frequentes) |
| Testar agora: "A Apple recusou (403 ...)" | `InvalidProviderToken`: confira `APNS_KEY_ID`, `APNS_TEAM_ID` e o `APNS_P8` no Worker; `TopicDisallowed`: o App ID `com.gtm.nobreak` sem Push Notifications |
| Testar agora: "A Apple recusou (400 BadDeviceToken)" | o app foi assinado para outro ambiente: me mande o resumo do build |
| O link assinado não instala ("Não foi possível instalar") | o iPhone não está em Devices quando o build rodou: registre e rode o build de novo (Actions › Run workflow) |
| Build: "O link assinado falhou" (vermelho, mas o IPA da AltStore saiu) | copie a linha com `!!!` do passo "Assinar pela sua conta"; se não houver, baixe o artefato `logs` e salve o `export.log` em `app-ios\logs\` |
| Build: "The job was not acquired by Runner" | faltou Mac no GitHub, não é o código. O `reexecutar.yml` pede de novo sozinho, por quase 6 h (para pedir à mão: abra a execução › **Re-run jobs**) |
| Toquei em Instalar e o ícone não anda | feche o Nobreak pelo seletor de apps e espere; se continuar, toque em Instalar de novo. Não apague o ícone: a chave e os eventos iriam junto |
| **Build vermelho** no Actions | me avise: o erro aparece escrito na execução "Reexecutar quando falta Mac", que eu leio sem login. Se não aparecer, abra a execução › passo **Resumo dos erros**, ou baixe o artefato `logs` e salve o `xcodebuild.log` em `app-ios\logs\` (essa pasta não sobe ao GitHub); me avise que eu leio de lá |
