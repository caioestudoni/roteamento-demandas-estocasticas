module LimitanteAlpha

using ..ProjetoOI: Instancia, PoliticaRecurso, Fracao, racional, conferir_rota,
                   convoluir_demanda, decidir_apos, transicao_recurso

export piso_alpha, piso_alpha_orientado

"Piso de recurso para cadeias fixas de clientes e um bloco cuja ordem fica aberta."
function piso_alpha_orientado(i::Instancia,p::PoliticaRecurso,prefixo,bloco,sufixo;
                              carga_inicial::Int=i.Q)
    0 <= carga_inicial <= i.Q || throw(ArgumentError("Carga inicial invalida"))
    isempty(bloco) && throw(ArgumentError("O bloco aberto deve conter clientes"))
    conferir_rota(i,[1;collect(prefixo);collect(bloco);collect(sufixo);1])
    fixos = [collect(Int,prefixo);collect(Int,sufixo);1]
    ultimo_prefixo = length(prefixo)
    abertos_iniciais = Tuple(sort!(collect(Int,bloco)))
    memo = Dict{Tuple{Int,Tuple{Vararg{Int}},Int,Int},Fracao}()
    dados_futuros = Dict{Tuple{Tuple{Vararg{Int}},Int},NamedTuple}()

    function futuros(abertos,k)
        get!(dados_futuros,(abertos,k)) do
            clientes = [collect(Int,abertos);fixos[k:end-1]]
            soma = Dict(0=>racional(1))
            for v in clientes
                soma = convoluir_demanda(i.demandas[v],soma)
            end
            media = isempty(clientes) ? racional(0) :
                sum(big(i.c[1,v]) for v in clientes)//BigInt(length(clientes))
            proximos = if k <= ultimo_prefixo || isempty(abertos)
                ((cliente=fixos[k],abertos,k=k+1),)
            else
                map(v -> (cliente=v,abertos=filter(!=(v),abertos),k=k),abertos)
            end
            (;soma,media,proximos)
        end
    end

    function F(atual,abertos,k,q)
        atual==1 && return racional(0)
        get!(memo,(atual,abertos,k,q)) do
            d = i.demandas[atual]
            dados = futuros(abertos,k)
            esperado = racional(0)
            for (v,prob) in zip(d.valores,d.probabilidades)
                restante = q-v
                menor = minimum(dados.proximos) do prox
                    passo = transicao_recurso(i,atual,prox.cliente,restante,
                        () -> decidir_apos(i,atual,prox.cliente,restante,p,dados.soma,() -> dados.media))
                    passo.custo+F(prox.cliente,prox.abertos,prox.k,passo.carga)
                end
                esperado += prob*menor
            end
            esperado
        end
    end

    custo = minimum(prox -> F(prox.cliente,prox.abertos,prox.k,carga_inicial),futuros(abertos_iniciais,1).proximos)
    return (;custo,estados=length(memo))
end

"Menor dos pisos direcionais, pois a rota inteira pode ser usada nos dois sentidos."
function piso_alpha(i::Instancia,p::PoliticaRecurso,prefixo,bloco,sufixo)
    direto = piso_alpha_orientado(i,p,prefixo,bloco,sufixo)
    inverso = piso_alpha_orientado(i,p,reverse(sufixo),bloco,reverse(prefixo))
    return (piso=min(direto.custo,inverso.custo),direto=direto.custo,inverso=inverso.custo,
            estados=direto.estados+inverso.estados)
end

end
