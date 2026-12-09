module ProjetoOI

export Demanda, Instancia, PoliticaRecurso, Politica, PoliticaClassica,
       PoliticaRisco, PoliticaDistancia, Metricas, racional, avaliar_orientacao,
       avaliar_rota, enumerar_rotas, enumerar_cenarios, executar_cenario,
       decisao_politica, custo_planejado, demanda_media, custos_euclidianos
const Fracao = Rational{BigInt}
racional(x::Integer) = BigInt(x) // BigInt(1)
racional(x::Rational) = BigInt(numerator(x)) // BigInt(denominator(x))
function racional(x::AbstractString)
    partes = split(replace(x, "//" => "/"), "/")
    length(partes) == 1 && return parse(BigInt, partes[1]) // BigInt(1)
    length(partes) == 2 || throw(ArgumentError("Fracao invalida: $x"))
    return parse(BigInt, partes[1]) // parse(BigInt, partes[2])
end
racional(x::AbstractFloat) = throw(ArgumentError("Use fracao exata: 1//10 ou \"1/10\", em vez de $x"))

struct Demanda
    valores::Vector{Int}
    probabilidades::Vector{Fracao}
    function Demanda(valores, probabilidades)
        v, p = Int.(valores), racional.(probabilidades)
        isempty(v) && throw(ArgumentError("Suporte vazio"))
        length(v) == length(p) || throw(ArgumentError("Valores e probabilidades com tamanhos diferentes"))
        issorted(v) && allunique(v) || throw(ArgumentError("Suporte deve ser crescente, sem repeticoes"))
        all(>=(0), v) || throw(ArgumentError("Demanda negativa"))
        all(>(0), p) || throw(ArgumentError("Probabilidades devem ser positivas"))
        sum(p) == 1 || throw(ArgumentError("Probabilidades devem somar exatamente 1"))
        new(v, p)
    end
end

abstract type PoliticaRecurso end
struct Politica <: PoliticaRecurso
    inferior::Fracao
    superior::Fracao
    function Politica(inferior, superior)
        a, b = racional(inferior), racional(superior)
        0 <= a < b <= 1 || throw(ArgumentError("Exige-se 0 <= limiar inferior < superior <= 1"))
        new(a, b)
    end
end

struct PoliticaClassica <: PoliticaRecurso end
struct PoliticaDistancia <: PoliticaRecurso end

struct PoliticaRisco <: PoliticaRecurso
    theta::Fracao
    function PoliticaRisco(theta)
        t = racional(theta)
        0 <= t <= 1 || throw(ArgumentError("Exige-se 0 <= theta_risco <= 1"))
        new(t)
    end
end

struct Instancia
    nome::String
    c::Matrix{Int}
    demandas::Vector{Demanda}
    Q::Int
    b::Fracao
    function Instancia(nome, custos::AbstractMatrix{<:Integer}, demandas, Q::Integer, b)
        c, ds, capacidade, penalidade = Matrix{Int}(custos), collect(demandas), Int(Q), racional(b)
        n = length(ds)
        n >= 2 || throw(ArgumentError("Exige deposito e pelo menos um cliente"))
        size(c) == (n, n) || throw(ArgumentError("Matriz de custos com tamanho incorreto"))
        c == transpose(c) || throw(ArgumentError("Grafo deve ser nao direcionado"))
        all(>=(0), c) && all(c[i, i] == 0 for i in 1:n) || throw(ArgumentError("Custos invalidos"))
        capacidade > 0 && penalidade >= 0 || throw(ArgumentError("Capacidade ou penalidade invalida"))
        ds[1].valores == [0] && ds[1].probabilidades == [1] || throw(ArgumentError("Deposito deve ter demanda zero"))
        all(0 < v < capacidade for d in ds[2:end] for v in d.valores) ||
            throw(ArgumentError("Cada demanda de cliente deve ser positiva e estritamente menor que Q"))
        new(String(nome), c, ds, capacidade, penalidade)
    end
end

struct Metricas
    custo::Fracao
    bf::Fracao
    rt::Fracao
    pr::Fracao
end
Metricas() = Metricas(racional(0), racional(0), racional(0), racional(0))
metricas(custo=0, bf=0, rt=0, pr=0) = Metricas(racional(custo), racional(bf), racional(rt), racional(pr))
Base.:+(a::Metricas, b::Metricas) = Metricas(a.custo+b.custo, a.bf+b.bf, a.rt+b.rt, a.pr+b.pr)
Base.:*(p::Rational, a::Metricas) = Metricas(p*a.custo, p*a.bf, p*a.rt, p*a.pr)
Base.:(==)(a::Metricas, b::Metricas) = all(getfield(a, k) == getfield(b, k) for k in fieldnames(Metricas))

media(d::Demanda) = sum(v*p for (v, p) in zip(d.valores, d.probabilidades))
demanda_media(i::Instancia, r) = sum((media(i.demandas[v]) for v in r[2:end-1]); init=racional(0))
custo_planejado(i::Instancia, r) = sum(i.c[r[j], r[j+1]] for j in 1:length(r)-1)
function conferir_rota(i::Instancia, r)
    length(r) >= 3 && r[1] == r[end] == 1 || throw(ArgumentError("Rota deve ser [1, clientes..., 1]"))
    all(2 <= v <= length(i.demandas) for v in r[2:end-1]) || throw(ArgumentError("Cliente invalido"))
    allunique(r[2:end-1]) || throw(ArgumentError("Rota repete cliente"))
    demanda_media(i, r) <= i.Q || throw(ArgumentError("Rota excede capacidade em demanda esperada"))
    nothing
end

function custos_euclidianos(coordenadas)
    n = length(coordenadas)
    all(length(p) == 2 for p in coordenadas) || throw(ArgumentError("Coordenadas devem ser pares"))
    [round(Int, hypot(coordenadas[a][1]-coordenadas[b][1], coordenadas[a][2]-coordenadas[b][2]))
     for a in 1:n, b in 1:n]
end
function convoluir_demanda(d::Demanda, soma)
    atual = Dict{Int,Fracao}()
    for (v, p) in zip(d.valores, d.probabilidades), (s, ps) in soma
        atual[v+s] = get(atual, v+s, racional(0)) + p*ps
    end
    return atual
end

function distribuicoes_sufixos(i::Instancia, r)
    L = length(r)
    ds = Vector{Dict{Int,Fracao}}(undef, L)
    ds[L] = Dict(0 => racional(1))
    for j in L-1:-1:2
        ds[j] = convoluir_demanda(i.demandas[r[j]],ds[j+1])
    end
    ds
end

risco(d::Demanda, q) = sum((p for (v, p) in zip(d.valores, d.probabilidades) if v > q); init=racional(0))
function distancia_favorece_pr(i, atual, seguinte, risco_total, media_deposito)
    i.c[1,atual] + i.c[1,seguinte] <
        i.c[atual,seguinte] + (2*media_deposito()+i.b)*risco_total
end

preventiva(i, atual, seguinte, p::PoliticaClassica, risco_proximo, risco_total, media_deposito) = false
preventiva(i, atual, seguinte, p::PoliticaRisco, risco_proximo, risco_total, media_deposito) = risco_proximo >= p.theta
preventiva(i, atual, seguinte, p::PoliticaDistancia, risco_proximo, risco_total, media_deposito) =
    distancia_favorece_pr(i,atual,seguinte,risco_total,media_deposito)
function preventiva(i, atual, seguinte, p::Politica, risco_proximo, risco_total, media_deposito)
    risco_proximo <= p.inferior && return false
    risco_proximo >= p.superior && return true
    distancia_favorece_pr(i,atual,seguinte,risco_total,media_deposito)
end

function decidir_apos(i, atual, seguinte, q, p::PoliticaRecurso, soma_futura, media_deposito)
    seguinte == 1 && return (acao=:fim, risco=racional(0), risco_total=racional(0))
    q == 0 && return (acao=:RT, risco=racional(1), risco_total=racional(1))
    q > 0 || throw(ArgumentError("Decisao preventiva requer capacidade pos-atendimento nao negativa"))
    risco_proximo = risco(i.demandas[seguinte], q)
    risco_total = sum((prob for (s, prob) in soma_futura if s > q); init=racional(0))
    acao = preventiva(i,atual,seguinte,p,risco_proximo,risco_total,media_deposito) ? :PR : :prosseguir
    (acao=acao, risco=risco_proximo, risco_total=risco_total)
end

function decidir(i, r, j, q, p::PoliticaRecurso, soma_futura)
    media_deposito() = sum(i.c[1,r[k]] for k in j+1:length(r)-1) // BigInt(length(r)-j-1)
    return decidir_apos(i,r[j],r[j+1],q,p,soma_futura,media_deposito)
end

function transicao_recurso(i, atual, seguinte, restante, decidir_preventiva)
    if restante < 0
        return (custo=2*i.c[1,atual]+i.b,carga=i.Q+restante,acao=:BF)
    end
    seguinte == 1 && return (custo=0,carga=restante,acao=:fim)
    acao = decidir_preventiva().acao
    if acao in (:RT,:PR)
        desvio = i.c[1,atual]+i.c[1,seguinte]-i.c[atual,seguinte]
        return (custo=desvio,carga=i.Q,acao)
    end
    return (custo=0,carga=restante,acao)
end

"Decisao em r[j] apos atendimento; j inclui a posicao inicial do deposito."
function decisao_politica(i::Instancia, r, j::Int, q::Int, p::PoliticaRecurso)
    conferir_rota(i, r)
    2 <= j < length(r) && 0 <= q <= i.Q || throw(ArgumentError("Estado invalido"))
    decidir(i, r, j, q, p, distribuicoes_sufixos(i, r)[j+1])
end

"Calcula o custo e as ações esperadas para uma ordem de visita."
function avaliar_orientacao(i::Instancia, r, p::PoliticaRecurso)
    conferir_rota(i, r)
    sufixos = distribuicoes_sufixos(i, r)
    memo = Dict{Tuple{Int,Int},Metricas}()
    function F(j::Int, q::Int)
        j == length(r) && return Metricas()
        get!(memo, (j,q)) do
            d, esperado = i.demandas[r[j]], Metricas()
            for (v, prob) in zip(d.valores, d.probabilidades)
                restante = q-v
                transicao = transicao_recurso(i,r[j],r[j+1],restante,
                                               () -> decidir(i,r,j,restante,p,sufixos[j+1]))
                valor = F(j+1,transicao.carga)
                acao = transicao.acao
                if acao in (:BF,:RT,:PR)
                    valor += metricas(transicao.custo,acao==:BF,acao==:RT,acao==:PR)
                end
                esperado = esperado + prob*valor
            end
            esperado
        end
    end
    valor = F(2, i.Q)
    (rota=collect(r), metricas=valor, estados=length(memo))
end

"Avalia os dois sentidos do ciclo e guarda o de menor custo esperado."
function avaliar_rota(i::Instancia, r, p::PoliticaRecurso)
    direta = avaliar_orientacao(i, r, p)
    inversa = avaliar_orientacao(i, reverse(r), p)
    melhor = inversa.metricas.custo < direta.metricas.custo ? inversa : direta
    planejado = custo_planejado(i, r)
    (rota=melhor.rota, planejado=planejado, metricas=melhor.metricas,
     total=planejado+melhor.metricas.custo, direta=direta, inversa=inversa)
end
function prob_soma_bruta(i, clientes, q)
    total = racional(0)
    function visitar(k, soma, peso)
        if k > length(clientes)
            soma > q && (total += peso)
            return
        end
        d = i.demandas[clientes[k]]
        for (v, p) in zip(d.valores, d.probabilidades)
            visitar(k+1, soma+v, peso*p)
        end
    end
    visitar(1, 0, racional(1))
    total
end

function mapa_independente(i, r, p)
    mapa = Dict{Tuple{Int,Int},Bool}()
    for j in 2:length(r)-2, q in 1:i.Q
        d = i.demandas[r[j+1]]
        falha = racional(0)
        for k in eachindex(d.valores)
            d.valores[k] > q && (falha += d.probabilidades[k])
        end
        retornar = false
        comparar_distancia = p isa PoliticaDistancia
        if p isa PoliticaRisco
            retornar = falha >= p.theta
        elseif p isa Politica
            retornar = falha >= p.superior
            comparar_distancia = p.inferior < falha < p.superior
        end
        if comparar_distancia
            futuros = r[j+1:end-1]
            psoma = prob_soma_bruta(i, futuros, q)
            medio = sum(i.c[1,v] for v in futuros) // BigInt(length(futuros))
            retornar = i.c[r[j],1]+i.c[1,r[j+1]] <
                i.c[r[j],r[j+1]] + psoma*(2*medio+i.b)
        end
        mapa[(j,q)] = retornar
    end
    mapa
end

"Executa fisicamente um cenario; desconta a viagem planejada ao final."
function executar_cenario(i::Instancia, r, realizacoes, p::PoliticaRecurso; mapa=nothing)
    conferir_rota(i, r)
    length(realizacoes) == length(r)-2 || throw(ArgumentError("Cenario com tamanho incorreto"))
    all(realizacoes[j-1] in i.demandas[r[j]].valores for j in 2:length(r)-1) ||
        throw(ArgumentError("Realizacao fora do suporte"))
    decisoes = isnothing(mapa) ? mapa_independente(i, r, p) : mapa
    anterior, capacidade, viagem = 1, i.Q, 0
    bf, rt, pr, penalidade = 0, 0, 0, racional(0)
    trajeto = Int[1]
    for j in 2:length(r)-1
        cliente, demanda = r[j], realizacoes[j-1]
        viagem += i.c[anterior,cliente]
        push!(trajeto, cliente)
        if demanda > capacidade
            viagem += 2*i.c[cliente,1]
            append!(trajeto, [1,cliente])
            penalidade += i.b
            bf += 1
            capacidade = i.Q-(demanda-capacidade)
            anterior = cliente
            continue
        end
        capacidade -= demanda
        anterior = cliente
        if j < length(r)-1 && capacidade == 0
            viagem += i.c[cliente,1]
            push!(trajeto, 1)
            anterior, capacidade = 1, i.Q
            rt += 1
        elseif j < length(r)-1 && decisoes[(j,capacidade)]
            viagem += i.c[cliente,1]
            push!(trajeto, 1)
            anterior, capacidade = 1, i.Q
            pr += 1
        end
    end
    viagem += i.c[anterior,1]
    push!(trajeto, 1)
    (metricas=metricas(viagem-custo_planejado(i,r)+penalidade,bf,rt,pr),
     custo_viagem=viagem, penalidade=penalidade, trajeto=trajeto)
end

"Confere uma ordem de visita enumerando todos os cenários de demanda."
function enumerar_cenarios(i::Instancia, r, p::PoliticaRecurso; max_cenarios=100_000)
    conferir_rota(i, r)
    quantidade = prod(BigInt(length(i.demandas[v].valores)) for v in r[2:end-1])
    quantidade <= max_cenarios || throw(ArgumentError("Enumeracao de cenarios excede limite operacional"))
    mapa = mapa_independente(i, r, p)
    realizacoes = zeros(Int, length(r)-2)
    esperado, massa, visitados = Metricas(), racional(0), 0
    function visitar(k, peso)
        if k > length(realizacoes)
            valor = executar_cenario(i, r, realizacoes, p; mapa=mapa).metricas
            esperado += peso*valor
            massa += peso
            visitados += 1
            return
        end
        d = i.demandas[r[k+1]]
        for (v, prob) in zip(d.valores, d.probabilidades)
            realizacoes[k] = v
            visitar(k+1, peso*prob)
        end
    end
    visitar(1, racional(1))
    massa == 1 || error("Massa de probabilidade incorreta")
    (metricas=esperado, cenarios=visitados, massa=massa)
end

"Enumera os ciclos de um veículo, avaliando os dois sentidos de cada rota."
function enumerar_rotas(i::Instancia, p::PoliticaRecurso;
                        validar_cenarios=false, max_clientes=8, paralelo=false)
    clientes = collect(2:length(i.demandas))
    length(clientes) <= max_clientes || throw(ArgumentError("Instancia excede limite operacional de clientes"))
    conferir_rota(i, [1;clientes;1])
    resultados = NamedTuple[]
    function visitar!(resultados, clientes, k)
        if k > length(clientes)
            length(clientes) > 1 && clientes[1] > clientes[end] && return
            r = [1;clientes;1]
            e = avaliar_rota(i, r, p)
            if validar_cenarios
                for orientacao in (e.direta,e.inversa)
                    referencia = enumerar_cenarios(i, orientacao.rota, p)
                    orientacao.metricas == referencia.metricas ||
                        error("Divergencia entre recursao e cenarios em $(orientacao.rota)")
                end
            end
            push!(resultados, e)
            return
        end
        for j in k:length(clientes)
            clientes[k],clientes[j] = clientes[j],clientes[k]
            visitar!(resultados,clientes,k+1)
            clientes[k],clientes[j] = clientes[j],clientes[k]
        end
    end
    if paralelo && Threads.nthreads() > 1 && length(clientes) > 1
        tarefas = map(eachindex(clientes)) do j
            Threads.@spawn begin
                permutacao = copy(clientes)
                permutacao[1],permutacao[j] = permutacao[j],permutacao[1]
                bloco = NamedTuple[]
                visitar!(bloco,permutacao,2)
                bloco
            end
        end
        for tarefa in tarefas
            append!(resultados,fetch(tarefa))
        end
    else
        visitar!(resultados,clientes,1)
    end
    sort!(resultados; by=e->(e.total,Tuple(e.rota)))
    (melhor=first(resultados), resultados=resultados, ciclos=length(resultados),
     orientacoes=length(clientes)==1 ? 1 : 2*length(resultados))
end

end
