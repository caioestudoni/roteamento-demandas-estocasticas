include("apoio.jl")

function caso_alpha()
    custos = [a==b ? 0 : a==1 || b==1 ? 6 : 4 for a in 1:6, b in 1:6]
    for (v,c) in [(4,5),(5,6)]
        custos[v,6] = custos[6,v] = c
    end
    demandas = [Demanda([0],[1]),Demanda([1,10],[4//5,1//5]),
                fill(Demanda([2],[1]),3)...,Demanda([1,15],[3//5,2//5])]
    return Instancia("alpha_bloco_tres",custos,demandas,16,6),Politica(9//20,11//20)
end

const ORDENS_ALPHA = [(a,b,c) for a in 3:5 for b in 3:5 for c in 3:5 if a != b && a != c && b != c]
const NOMES_ALPHA = ("DEP","A","B","C","D","E")
nome_rota(r) = join((NOMES_ALPHA[v] for v in r),'-')
desvio(i,a,b) = i.c[a,1]+i.c[1,b]-i.c[a,b]
custo_bf(i,v) = 2*i.c[v,1]+i.b

function cauda(i,r,p,q)
    j = length(r)-2
    atual,seguinte = r[j],r[j+1]
    restante = q-only(i.demandas[atual].valores)
    restante >= 0 || error("A carga deste controle deve cobrir o ultimo cliente do bloco")
    decisao = decisao_politica(i,r,j,restante,p)
    if decisao.acao in (:RT,:PR)
        return racional(desvio(i,atual,seguinte))
    end
    risco = sum((pr for (d,pr) in zip(i.demandas[seguinte].valores,i.demandas[seguinte].probabilidades)
                 if d>restante);init=racional(0))
    return risco*custo_bf(i,seguinte)
end

function leitura_literal(i,rotas,p)
    primeiro = i.demandas[first(rotas)[2]]
    valor = racional(0)
    for (demanda,prob) in zip(primeiro.valores,primeiro.probabilidades)
        q = i.Q-demanda
        acoes = [decisao_politica(i,r,2,q,p).acao for r in rotas]
        allequal(acoes) || error("Acao na entrada do bloco deve ser comum neste controle")
        retorno = first(acoes) in (:RT,:PR)
        custo_desvio = retorno ? minimum(desvio(i,r[2],r[3]) for r in rotas) : 0
        q_bloco = retorno ? i.Q : q
        valor += prob*(custo_desvio+minimum(cauda(i,r,p,q_bloco) for r in rotas))
    end
    return valor
end

function condicional_a10(i,r,p)
    mapa = ProjetoOI.mapa_independente(i,r,p)
    saida = i.demandas[r[end-1]]
    custo = racional(0)
    for (demanda,prob) in zip(saida.valores,saida.probabilidades)
        ref = executar_cenario(i,r,[10,2,2,2,demanda],p;mapa)
        ref.trajeto == [r[1:end-2];1;r[end-1:end]] || error("Trajeto do controle divergiu")
        ref.metricas.bf==0 && ref.metricas.pr==0 && ref.metricas.rt==1 || error("Acoes do controle divergiram")
        custo += prob*ref.metricas.custo
    end
    return custo
end

function isolar_alpha(rotulo)
    saida = criar_saida(rotulo)
    i,p = caso_alpha()
    rotas = [[1,2,ordem...,6,1] for ordem in ORDENS_ALPHA]
    length(rotas)==6 && demanda_media(i,first(rotas))==77//5 || error("Dados do teste divergiram")
    linhas = map(rotas) do r
        avaliada = avaliar_rota(i,r,p)
        a,b = avaliada.direta,avaliada.inversa
        for orientacao in (a,b)
            ref = enumerar_cenarios(i,orientacao.rota,p)
            ref.cenarios==4 && ref.metricas==orientacao.metricas || error("Avaliacao independente divergiu")
        end
        condicional = condicional_a10(i,r,p)
        condicional == desvio(i,r[end-2],r[end-1]) || error("Custo condicional divergiu")
        ultimo_q6 = cauda(i,r,p,6)
        ultimo_q6==36//5 || error("Custo na ultima posicao divergiu")
        return (ordem=join((NOMES_ALPHA[v] for v in r[3:5]),'-'),rota_direta=nome_rota(r),
            rota_inversa=nome_rota(reverse(r)),planejado=custo_planejado(i,r),
            recurso_direto_exato=fracao(a.metricas.custo),recurso_inverso_exato=fracao(b.metricas.custo),
            minimo_do_ciclo_exato=fracao(min(a.metricas.custo,b.metricas.custo)),
            condicional_na_entrada_q6_exato=fracao(condicional),ultimo_com_q6_exato=fracao(ultimo_q6))
    end
    minimo_direto = minimum(racional(x.recurso_direto_exato) for x in linhas)
    minimo_inverso = minimum(racional(x.recurso_inverso_exato) for x in linhas)
    condicional_direto = minimum(racional(x.condicional_na_entrada_q6_exato) for x in linhas)
    literal_direto = leitura_literal(i,rotas,p)
    literal_inverso = leitura_literal(i,reverse.(rotas),p)
    condicional_direto==6 && minimo_direto==174//25 && minimo_inverso==114//25 ||
        error("Minimos exatos do controle divergiram")
    literal_direto==36//5 > minimo_direto && literal_inverso==12//5 < minimo_inverso ||
        error("Comparacao com a leitura literal divergiu")

    escrever_csv(joinpath(saida,"seis_ordens.csv"),linhas)
    escrever_csv(joinpath(saida,"resumo.csv"),[
        (escopo="condicional_direto_com_q6",minimo_exato=fracao(condicional_direto),eq22_literal=fracao(36//5)),
        (escopo="rota_completa_direta",minimo_exato=fracao(minimo_direto),eq22_literal=fracao(literal_direto)),
        (escopo="rota_completa_inversa",minimo_exato=fracao(minimo_inverso),eq22_literal=fracao(literal_inverso)),
        (escopo="minimo_entre_orientacoes",minimo_exato=fracao(min(minimo_direto,minimo_inverso)),
         eq22_literal=fracao(min(literal_direto,literal_inverso)))])

    meta = Dict("origem"=>"Controle sintetico do projeto; dados definidos na funcao caso_alpha",
        "fim_utc"=>utc(),"julia"=>string(VERSION),"ordens"=>length(linhas),"orientacoes_conferidas"=>12,
        "cenarios_por_orientacao"=>4,"solver"=>"nenhum")
    open(joinpath(saida,"metadados.toml"),"w") do io
        TOML.print(io,meta;sorted=true)
    end
    println("Seis ordens em ambos os sentidos conferidas por cenarios")
    println("Minimos direcionais exatos: ",minimo_direto," e ",minimo_inverso)
    println("Leitura literal da Eq. (22), com prefixo: ",literal_direto," e ",literal_inverso)
    println("Resultados em ",saida)
end

if abspath(PROGRAM_FILE)==abspath(@__FILE__)
    length(ARGS)==1 || error("Uso: isolar_rota_parcial_alpha.jl rotulo")
    isolar_alpha(only(ARGS))
end
