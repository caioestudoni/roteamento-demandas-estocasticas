include("apoio.jl")

function executar_dois_produtos(custos,capacidade,demandas,penalidade_bf)
    estoque = capacidade
    trajeto = [1]
    atendimentos = NamedTuple[]
    for (posicao,demanda) in enumerate(demandas)
        cliente = posicao+1
        push!(trajeto,cliente)
        chegada = estoque
        falta = max.(demanda .- chegada,0)
        retorno = any(>(0),falta)
        if retorno
            push!(trajeto,1,cliente)
            estoque = capacidade .- falta
        else
            estoque = chegada .- demanda
        end
        push!(atendimentos,(;chegada,demanda,falta,retorno,saida=estoque))
    end
    push!(trajeto,1)
    viagem = sum(custos[a,b] for (a,b) in zip(trajeto,trajeto[2:end]))
    bf = count(a -> a.retorno,atendimentos)
    penalidade = bf*penalidade_bf
    return (;trajeto,atendimentos,viagem,bf,penalidade,total=viagem+penalidade)
end

function dados_dois_produtos()
    capacidade = (6,8)
    custo_bf = 2
    nomes = ("DEP","B","A","C")
    custos = [0 3 4 3; 3 0 2 3; 4 2 0 2; 3 3 2 0]
    demanda_b = (1,2)
    demandas_a = ((3,4),(3,7))
    probabilidades = (1//2,1//2)
    return (;capacidade,custo_bf,nomes,custos,demanda_b,demandas_a,probabilidades)
end

function experimento_interacao(rotulo)
    saida = criar_saida(rotulo)
    (;capacidade,custo_bf,nomes,custos,demanda_b,demandas_a,probabilidades) = dados_dois_produtos()
    demandas_c = ((1,0),(3,0))
    linhas = NamedTuple[]
    for (pedido_a,pa) in zip(demandas_a,probabilidades), pedido_c in demandas_c
        r = executar_dois_produtos(custos,capacidade,(demanda_b,pedido_a,pedido_c),custo_bf)
        a,c = r.atendimentos[2:3]
        push!(linhas,(demanda_a_beta=pedido_a[2],demanda_c_alpha=pedido_c[1],probabilidade=fracao(pa/2),
            retorno_em_a_por_beta=a.falta[2]>0,estoque_alpha_chegada_c=c.chegada[1],
            falta_alpha_em_c=c.falta[1],retornos=r.bf,custo_total=r.total,
            trajeto=join((nomes[v] for v in r.trajeto),'-')))
    end
    estoque_alpha_isolado = capacidade[1]-demanda_b[1]-first(demandas_a)[1]
    falta_alpha_isolado = count(d -> d[1]>estoque_alpha_isolado,demandas_c)//length(demandas_c)
    function condicional(pedido_beta)
        casos = filter(r -> r.demanda_a_beta==pedido_beta,linhas)
        return count(r -> r.falta_alpha_em_c>0,casos)//length(casos)
    end
    falta_alpha = sum(racional(r.probabilidade) for r in linhas if r.falta_alpha_em_c>0)
    custo = sum(racional(r.probabilidade)*r.custo_total for r in linhas)
    [(r.estoque_alpha_chegada_c,r.falta_alpha_em_c,r.custo_total) for r in linhas] ==
        [(2,0,10),(2,1,18),(6,0,20),(6,0,20)] || error("Cenarios divergiram das contas manuais")
    condicional(4)==1//2 && condicional(7)==0 && falta_alpha==1//4 &&
        falta_alpha_isolado==1//2 && custo==17 || error("Resumo divergiu das contas manuais")

    escrever_csv(joinpath(saida,"cenarios.csv"),linhas)
    escrever_csv(joinpath(saida,"resumo.csv"),[
        (medida="falta_alpha_em_c_dado_beta_a_4",valor=fracao(condicional(4))),
        (medida="falta_alpha_em_c_dado_beta_a_7",valor=fracao(condicional(7))),
        (medida="falta_alpha_em_c_com_reposicao_conjunta",valor=fracao(falta_alpha)),
        (medida="falta_alpha_em_c_olhando_apenas_alpha",valor=fracao(falta_alpha_isolado)),
        (medida="custo_esperado_com_reposicao_conjunta",valor=fracao(custo))])

    println("Falta de alfa em C com beta em A de 4 ou 7: ",condicional(4)," e ",condicional(7))
    println("Falta de alfa em C com reposicao conjunta: ",falta_alpha,"; olhando apenas alfa: ",falta_alpha_isolado)
    println("Resultados em ",saida)
end

if abspath(PROGRAM_FILE)==abspath(@__FILE__)
    length(ARGS)==1 || error("Uso: dois_produtos_interacao.jl rotulo")
    experimento_interacao(only(ARGS))
end
