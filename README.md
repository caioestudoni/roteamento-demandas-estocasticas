[README.md](https://github.com/user-attachments/files/36127919/README.md)
# Roteamento de veículos com demandas estocásticas

Código do meu trabalho final de Otimização Inteira, baseado no [artigo de Salavati-Khoshghalb et al. (2019)](https://doi.org/10.1007/s13676-018-0126-y).

## Como rodar

Use **Julia 1.12.6** e execute os comandos na raiz do repositório.

O piloto e os testes do avaliador rodam só com Julia.

```sh
julia --project=reproducao reproducao/testes/runtests.jl
julia --project=reproducao reproducao/experimentos/executar_comparacao_politicas.jl --rotulo=piloto
```

## Buscas com Gurobi

Configure a licença do Gurobi e rode a primeira linha uma vez para instalar as dependências. Depois, escolha uma das validações.

```sh
julia --project=reproducao/mestre -e "using Pkg; Pkg.instantiate()"
julia --threads=1 --project=reproducao/mestre reproducao/experimentos/validar_mestre_pequeno.jl mestre_piloto
julia --threads=1 --project=reproducao/mestre reproducao/experimentos/validar_integer_l_shaped.jl validacao_ils
```

## Outros experimentos do relatório

```sh
julia --threads=6 --project=reproducao/mestre reproducao/experimentos/ampliar_instancias_mestre.jl ampliacao
julia --project=reproducao reproducao/experimentos/isolar_rota_parcial_alpha.jl controle_alfa
julia --threads=1 --project=reproducao/mestre reproducao/experimentos/comparar_limitante_alpha.jl blocos_alfa
julia --project=reproducao reproducao/experimentos/dois_produtos_interacao.jl dois_produtos
```

A etapa de força bruta da ampliação levou cerca de 41 minutos no meu computador. Se o Julia der erro ao carregar o cache compilado no Windows, acrescente `--compiled-modules=no` ao comando.

## Onde ficam as saídas

Cada execução salva os arquivos em `reproducao/saidas/<rotulo>/`. Use um rótulo novo se for rodar de novo. Os CSVs do relatório já estão em [`reproducao/resultados/`](reproducao/resultados/).
