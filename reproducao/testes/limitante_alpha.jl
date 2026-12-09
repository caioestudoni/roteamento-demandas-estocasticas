using Test
include(joinpath(@__DIR__,"..","experimentos","isolar_rota_parcial_alpha.jl"))
include(joinpath(@__DIR__,"..","src","LimitanteAlpha.jl"))
using .LimitanteAlpha

function comparar_ordens_alpha(i,p,prefixo,bloco,sufixo)
    menor_direto,menor_inverso = nothing,nothing
    ordem = collect(Int,bloco)
    function visitar(k)
        if k>length(ordem)
            r = avaliar_rota(i,[1;prefixo;ordem;sufixo;1],p)
            direto,inverso = r.direta.metricas.custo,r.inversa.metricas.custo
            menor_direto = isnothing(menor_direto) ? direto : min(menor_direto,direto)
            menor_inverso = isnothing(menor_inverso) ? inverso : min(menor_inverso,inverso)
            return
        end
        for j in k:length(ordem)
            ordem[k],ordem[j] = ordem[j],ordem[k]
            visitar(k+1)
            ordem[k],ordem[j] = ordem[j],ordem[k]
        end
    end
    visitar(1)
    return menor_direto,menor_inverso
end

@testset "Limitante alfa adaptativo" begin
    @testset "O controle das seis ordens" begin
        i,p = caso_alpha()
        r = piso_alpha(i,p,[2],[3,4,5],[6])
        @test r.direto == 174//25 && r.inverso == 114//25 && r.piso == 114//25
        @test r.estados>0
        entrada = piso_alpha_orientado(i,p,Int[],[3,4,5],[6];carga_inicial=6)
        @test entrada.custo == 6
        @test_throws ArgumentError piso_alpha_orientado(i,p,[2],[3,4,5],[6];carga_inicial=17)
        @test_throws ArgumentError piso_alpha(i,p,[2],[3,4,5],[2,6])
    end

    @testset "Demandas estocasticas e ate cinco clientes no bloco" begin
        dados = joinpath(RAIZ,"resultados","ampliacao","dados_utilizados.toml")
        i = first(carregar_instancias(dados))
        clientes = collect(2:length(i.demandas))
        for p in (PoliticaClassica(),PoliticaDistancia(),PoliticaRisco(3//4),Politica(9//20,11//20)), m in 3:5
            prefixo,bloco,sufixo = clientes[1:1],clientes[2:m+1],clientes[m+2:end]
            direto,inverso = comparar_ordens_alpha(i,p,prefixo,bloco,sufixo)
            r = piso_alpha(i,p,prefixo,bloco,sufixo)
            @test r.direto <= direto && r.inverso <= inverso
            @test r.piso == min(r.direto,r.inverso)
        end
    end

    @testset "Escolher depois da demanda pode reduzir estritamente o piso" begin
        distancias = [0,3,1,6]
        c = [a==b ? 0 : distancias[a]+distancias[b] for a in 1:4, b in 1:4]
        ds = [Demanda([0],[1]),Demanda([1,6,10],[4//5,1//10,1//10]),Demanda([3],[1]),Demanda([5],[1])]
        i = Instancia("adaptacao_estrita",c,ds,12,0)
        p = PoliticaClassica()
        ordens = ([1,2,3,4,1],[1,2,4,3,1])
        @test all(r -> enumerar_cenarios(i,r,p).metricas.custo==7//5,ordens)
        @test piso_alpha_orientado(i,p,[2],[3,4],Int[]).custo==2//5
    end

    @testset "Desvio negativo e bloco de um cliente" begin
        c = custos_euclidianos([[1,1],[0,0],[2,2]])
        ds = [Demanda([0],[1]),Demanda([4],[1]),Demanda([4,8],[1//2,1//2])]
        i = Instancia("piso_negativo",c,ds,10,2)
        p = Politica(1//10,2//5)
        ref = avaliar_rota(i,[1,2,3,1],p)
        alpha = piso_alpha(i,p,Int[],[2],[3])
        @test alpha.piso == ref.metricas.custo == -1
        @test alpha.direto == ref.direta.metricas.custo && alpha.inverso == ref.inversa.metricas.custo
    end
end
