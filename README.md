# DellVolume

Faz as teclas normais de volume e mudo controlarem o Dell S3225QC quando ele é a saída de som,
e as de brilho (F1 e F2) sempre que ele estiver ligado.
Em qualquer outra saída, as teclas seguem para o macOS sem alteração.

- Solicitante: Paulo
- Data: 2026-12-23
- Referência: ISO/IEC 27001 A.9 (privilégio mínimo)

## Uso

    ./build.sh        # gera build/DellVolume.app
    ./build-pkg.sh    # gera dist/DellVolume-<versão>.pkg, que instala em Aplicativos e abre o app

Requer Mac com Apple Silicon, macOS 26 ou mais novo e um Dell S3225QC. Compilar exige o Xcode.
O instalador não é notarizado pela Apple. Se o macOS bloquear, use Ajustes do Sistema →
Privacidade e Segurança → Abrir Mesmo Assim.

O app não pede Acessibilidade. Enquanto o Dell é a saída de som, ele troca as teclas de volume por F18–F20 (e, com o Dell ligado, as de brilho por F16–F17)
(remapeamento HID temporário) e as recebe como atalhos globais. Ao mudar de saída ou encerrar, desfaz a troca.
Se o app for morto à força, abra-o e encerre-o de novo, ou reinicie o Mac, para devolver as teclas.

- Volume: 16 passos, como no macOS. Com Option+Shift, um quarto de passo.
- Ao trocar para o Dell, ele assume o volume (e o mudo) da saída anterior. Se ele só voltou do repouso, mantém o próprio volume.
- Brilho: mesmos passos do volume; nunca chega a zero. Em HDR o Dell ignora o DDC, então o app usa o controle do macOS
  (DisplayServices, privado); em SDR usa DDC.
- O indicador na tela usa Liquid Glass, com uma variante privada do NSGlassEffectView para a refração e CABackdropLayer para o miolo fosco (sem elas, usa o vidro padrão).
- `DellVolume --hud` mostra o indicador sem mexer no monitor.
- Mudo: zera o volume e restaura o valor anterior ao apertar de novo. Aumentar o volume também tira do mudo.
- Clicar no ícone abre um painel com volume, brilho, Audio Profile, Spatial Audio, Smart HDR e Sharpness.
  O topo mostra resolução, taxa e HDR em uso, e um botão abre a página do monitor na Dell. `DellVolume --panel` abre o app já com o painel.
- Ícone na barra: monitor com ondas (som no Dell), com "x" (mudo) ou vazio (outra saída).
- O início automático é ligado na primeira abertura a partir de Aplicativos; dá para desligar no menu do app.

Teste do monitor (muda volume e mudo por um instante e restaura):

    build/DellVolume.app/Contents/MacOS/DellVolume --selftest

## Limitações

Usa a API privada IOAVService (DDC/CI), que pode mudar em atualizações do macOS.
Só reconhece o modelo S3225QC, pelo EDID. Não usa rede. Só grava o volume a restaurar após o mudo.
O S3225QC ignora o comando DDC de mudo (0x8D); por isso o mudo usa volume 0.
