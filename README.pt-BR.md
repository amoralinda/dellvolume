# DellVolume

[English](README.md)

Um app pequeno para a barra de menus do macOS que faz as teclas normais de volume, mudo e brilho controlarem um **Dell S3225QC**, com um painel para os ajustes do próprio monitor.

> **Feito para o Dell S3225QC** (Dell 32 Plus 4K QD-OLED), o único modelo testado. Outro Dell também funciona se informar os mesmos códigos de controle, e só os ajustes iguais aparecem. Com qualquer outro monitor, os controles de monitor ficam inativos e as teclas seguem com o macOS.

![Painel nos modos claro e escuro](docs/panel.pt.png)

## O que faz

- **Teclas de volume e mudo** controlam o monitor quando ele é a saída de som. Em qualquer outra saída, voltam para o macOS.
- **Teclas de brilho** (F1/F2) controlam o monitor sempre que ele estiver conectado.
- **Option+Shift** com volume ou brilho anda um quarto de passo, como no macOS.
- **O volume acompanha você:** ao trocar para o Dell, ele assume o volume da saída anterior.
- **Painel** na barra de menus: volume, brilho, Audio Profile, Spatial Audio, Smart HDR e Sharpness, além da resolução, da taxa e do HDR em uso.
- **Mudo do microfone:** corta todos os microfones físicos no nível do sistema. Os apps continuam com o microfone aberto e recebem silêncio. Se outro app religar, ele muta de novo. Um ícone vermelho na barra avisa que está mudo. Funciona com qualquer monitor.
- **Indicador na tela** em Liquid Glass.

O microfone pode ser mutado pelo painel ou com **Fn (Globo) + Espaço**, depois de ligar esse atalho no painel. No NuPhy Air75 original, a tecla do gatinho envia exatamente isso. Com esse teclado conectado, o painel também oferece **Piscar teclado no mudo**: a luz lateral esquerda pisca até o microfone voltar.

A interface segue o idioma do macOS, em português ou inglês. Para escolher o idioma só deste app, use Ajustes do Sistema → Geral → Idioma e Região → Aplicativos.

## Instalar

Requer Mac com Apple Silicon, macOS 26 ou mais novo e um Dell compatível com o **DDC/CI ligado** (menu do monitor: Others → DDC/CI).

1. Baixe o `.pkg` em [Releases](https://github.com/amoralinda/dellvolume/releases/latest) e abra.
2. O instalador não é notarizado pela Apple. Se o macOS bloquear, vá em Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim.

O app abre ao iniciar a sessão; dá para desligar no painel. Ele não pede Acessibilidade, Monitoramento de Entrada nem acesso ao microfone (só muda o ajuste de mudo, nunca ouve) e não acessa a rede. O botão de info abre a página da Dell no navegador.

Para remover, encerre pelo painel (isso devolve as teclas ao macOS) e jogue o app no Lixo.

## Compilar

Requer o Xcode.

```bash
./build.sh
```

O resultado fica em `build/DellVolume.app`. `./build-pkg.sh` também gera o instalador em `dist/`.

O funcionamento interno, os códigos DDC e as limitações estão no [README em inglês](README.md#how-it-works).

## Licença e marcas

Código sob a [licença MIT](LICENSE): pode usar, modificar e distribuir, mantendo o aviso de autoria. Projeto não oficial, sem vínculo com a Dell ou a Apple. A marca e o logo da Dell pertencem à Dell Inc. e **não** fazem parte da licença MIT; troque `AppIcon.png` e `DellLogo` se for distribuir a sua versão.
