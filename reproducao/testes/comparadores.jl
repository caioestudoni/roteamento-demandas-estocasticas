include(joinpath(@__DIR__, "casos_comparadores.jl"))

@testset "Comparadores: classica, risco e distancia" begin
    @testset "Referencias manuais e cenarios independentes" begin
        for caso in casos_comparadores()
            @testset "$(caso.nome)" begin
                a = avaliar_orientacao(caso.instancia,caso.rota,caso.politica)
                b = enumerar_cenarios(caso.instancia,caso.rota,caso.politica)
                @test a.metricas == caso.esperado
                @test b.metricas == caso.esperado
                @test b.massa == 1
            end
        end
    end

    @testset "Igualdade nos cinco limiares superiores" begin
        for (lo,hi) in ((9//20,11//20),(7//20,13//20),(1//4,3//4),(3//20,17//20),(1//20,19//20))
            i = Instancia("fronteira",[0 3 4;3 0 5;4 5 0],
                [Demanda([0],[1]),Demanda([5],[1]),Demanda([1,21],[1-hi,hi])],25,2)
            r = [1,2,3,1]
            @test decisao_politica(i,r,2,20,PoliticaRisco(hi)).risco == hi
            @test decisao_politica(i,r,2,20,PoliticaRisco(hi)).acao == :PR
            @test decisao_politica(i,r,2,20,Politica(lo,hi)).acao == :PR
            @test decisao_politica(i,r,2,20,PoliticaRisco(hi+1//100)).acao == :prosseguir
            @test decisao_politica(i,r,2,20,PoliticaRisco(hi-1//100)).acao == :PR
            @test avaliar_orientacao(i,r,PoliticaRisco(hi)).metricas ==
                enumerar_cenarios(i,r,PoliticaRisco(hi)).metricas
        end
    end

    @testset "Distancia fora da faixa intermediaria e risco acumulado" begin
        caso = casos_comparadores()[11]
        i,r = caso.instancia,caso.rota
        d = decisao_politica(i,r,2,6,PoliticaDistancia())
        @test d.risco == 0
        @test d.risco_total == 3//20
        @test d.acao == :PR
        @test decisao_politica(i,r,2,6,Politica(9//20,11//20)).acao == :prosseguir
        @test decisao_politica(i,r,2,6,PoliticaRisco(11//20)).acao == :prosseguir
    end

    @testset "BF nao abre uma segunda decisao preventiva" begin
        i = Instancia("dois_BF",[0 4 4 5;4 0 1 4;4 1 0 4;5 4 4 0],
            [Demanda([0],[1]),Demanda([2,8],[9//10,1//10]),
             Demanda([1,4],[4//5,1//5]),Demanda([1,9],[1//2,1//2])],10,2)
        r = [1,2,3,4,1]
        for p in (PoliticaClassica(),PoliticaRisco(1//2),PoliticaDistancia())
            s = executar_cenario(i,r,[8,4,9],p)
            @test s.metricas == Metricas(racional(22),racional(2),racional(0),racional(0))
            @test s.trajeto == [1,2,3,1,3,4,1,4,1]
            @test avaliar_orientacao(i,r,p).metricas == enumerar_cenarios(i,r,p).metricas
        end
        @test decisao_politica(i,r,3,8,PoliticaRisco(1//2)).acao == :PR
        @test decisao_politica(i,r,3,8,PoliticaDistancia()).acao == :PR
    end

    @testset "Mesmo passado e futuros diferentes" begin
        i = casos_controle()[2].instancia
        r = [1,2,3,1]
        for demandas in ([4,4],[4,8])
            @test executar_cenario(i,r,demandas,PoliticaRisco(11//20)).trajeto[1:3] == [1,2,3]
            @test executar_cenario(i,r,demandas,PoliticaDistancia()).trajeto[1:4] == [1,2,1,3]
        end
    end

    @testset "Otimos de duas orientacoes calculados a mao" begin
        i = casos_controle()[2].instancia
        for (p,total) in ((PoliticaClassica(),16),(PoliticaRisco(11//20),13),
                          (PoliticaDistancia(),13),(Politica(9//20,11//20),13))
            b = enumerar_rotas(i,p;validar_cenarios=true)
            @test b.melhor.total == total
            @test b.melhor.rota == [1,3,2,1]
            @test b.ciclos == 1
        end
    end

    @testset "Enumeração de ciclos independente para tres clientes" begin
        i = casos_controle()[4].instancia
        for p in (PoliticaClassica(),PoliticaDistancia(),PoliticaRisco(11//20),PoliticaRisco(19//20))
            valores = Rational{BigInt}[]
            for t in Iterators.product(2:4,2:4,2:4)
                allunique(t) || continue
                r = [1;collect(t);1]
                push!(valores,custo_planejado(i,r)+enumerar_cenarios(i,r,p).metricas.custo)
            end
            b = enumerar_rotas(i,p;validar_cenarios=true)
            @test length(valores) == 6
            @test b.ciclos == 3
            @test b.melhor.total == minimum(valores)
        end
    end

    @testset "Dominio, extremos e rota unitaria" begin
        @test_throws ArgumentError PoliticaRisco(-1//10)
        @test_throws ArgumentError PoliticaRisco(11//10)
        @test_throws ArgumentError PoliticaRisco(0.55)
        i = casos_controle()[2].instancia
        r = [1,2,3,1]
        @test decisao_politica(i,r,2,6,PoliticaRisco(1)).acao == :prosseguir
        @test decisao_politica(i,r,2,2,PoliticaRisco(1)).acao == :PR
        @test decisao_politica(i,r,2,9,PoliticaRisco(0)).acao == :PR
        u = Instancia("unitaria",[0 7;7 0],
            [Demanda([0],[1]),Demanda([3,9],[1//2,1//2])],10,2)
        for p in (PoliticaClassica(),PoliticaRisco(0),PoliticaRisco(1),PoliticaDistancia())
            @test decisao_politica(i,r,2,0,p).acao == :RT
            @test decisao_politica(i,r,3,0,p).acao == :fim
            e = enumerar_rotas(u,p;validar_cenarios=true).melhor
            @test e.total == 14
            @test e.metricas == Metricas()
        end
    end
end
