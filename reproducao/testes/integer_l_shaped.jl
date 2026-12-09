using Test, Gurobi
include(joinpath(@__DIR__,"..","src","ProjetoOI.jl"))
include(joinpath(@__DIR__,"..","src","MestrePequeno.jl"))
include(joinpath(@__DIR__,"..","src","IntegerLShaped.jl"))
using .ProjetoOI, .IntegerLShaped

@testset "Integer L-Shaped para um veiculo" begin
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    dep = Demanda([0],[1])
    ds = [dep,Demanda([4],[1]),Demanda([4,8],[1//2,1//2]),Demanda([1],[1])]
    c = [0 3 3 3; 3 0 4 2; 3 4 0 2; 3 2 2 0]
    i = Instancia("mudanca_de_incumbente",c,ds,12,8)
    @testset "Exclusao e certificado pelo esgotamento de melhoras" begin
        for p in (Politica(1//4,3//4),PoliticaClassica(),PoliticaDistancia(),PoliticaRisco(3//4))
            exato = enumerar_rotas(i,p;validar_cenarios=true).melhor.total
            for limitantes_parciais in (false,true)
                r = resolver_integer_l_shaped(i,p;optimizer,limitantes_parciais)
                @test r.melhor.total == r.limite_inferior == exato
                @test r.encerramento == :otimo && r.resolucoes == 1
                !limitantes_parciais && @test r.cortes_parciais == 0
            end
        end
        r = resolver_integer_l_shaped(i,PoliticaClassica();optimizer,limitantes_parciais=false)
        @test r.cortes_exclusao > 0
    end

    @testset "Piso negativo e corte de conectividade" begin
        c = custos_euclidianos([[1,1],[0,0],[2,2]])
        ds = [dep,Demanda([4],[1]),Demanda([4,8],[1//2,1//2])]
        pequeno = Instancia("piso_negativo",c,ds,10,2)
        p = Politica(1//10,2//5)
        r = resolver_integer_l_shaped(pequeno,p;optimizer)
        @test r.piso == -1 && r.melhor.total == r.limite_inferior == 4
        c = [a==b ? 0 : (a<=3)==(b<=3) ? 1 : 10 for a in 1:6, b in 1:6]
        grupos = Instancia("dois_triangulos",c,[dep;fill(Demanda([1],[1]),5)],10,0)
        r = resolver_integer_l_shaped(grupos,PoliticaClassica();optimizer)
        @test r.cortes_conectividade > 0 && r.melhor.total == r.limite_inferior == 24
        r = resolver_integer_l_shaped(grupos,PoliticaClassica();optimizer,limite_segundos=0)
        @test r.encerramento == :tempo && r.resolucoes == 0
        @test r.limite_inferior == 6 < 24 <= r.melhor.total
    end

    @testset "Faixa numerica conferida antes de avaliar a rota" begin
        demanda = Demanda([1],[1])
        uma = Instancia("unitaria",[0 3;3 0],[dep,demanda],5,0)
        r = resolver_integer_l_shaped(uma,PoliticaClassica();optimizer)
        @test r.encerramento == :rota_unitaria && r.melhor.total == r.limite_inferior == 6
        c = [0 typemax(Int);typemax(Int) 0]
        enorme = Instancia("grande",c,[dep,demanda],5,0)
        @test_throws ArgumentError resolver_integer_l_shaped(enorme,PoliticaClassica();optimizer)
    end

    @testset "Bloco de dois clientes admite exatamente duas ordens" begin
        for n in (4,5,6)
            c = [a==b ? 0 : 1 for a in 1:n, b in 1:n]
            j = Instancia("bloco",c,[dep;fill(Demanda([1],[1]),n-1)],10,0)
            arestas = [(a,b) for a in 1:n for b in a+1:n]
            indice = Dict(e=>k for (k,e) in enumerate(arestas))
            rota = [collect(1:n);1]
            bloco = IntegerLShaped.bloco_de_dois(rota,indice)
            @test length(bloco.fixas) == n-2
            esperadas = Set(Tuple(IntegerLShaped.ciclo_indices(r,indice)) for r in (rota,bloco.alternativa))
            compativeis = Set(Tuple(a) for r in enumerar_rotas(j,PoliticaClassica()).resultados
                for a in (IntegerLShaped.ciclo_indices(r.rota,indice),) if issubset(bloco.fixas,a))
            @test compativeis == esperadas
            x = zeros(length(arestas))
            for ciclo in esperadas
                x[collect(ciclo)] .+= 0.5
            end
            parcial = IntegerLShaped.bloco_fracionario(n,arestas,indice,x)
            @test Set(parcial.fixas) == Set(bloco.fixas)
            @test Set(Tuple(IntegerLShaped.ciclo_indices(r,indice))
                      for r in (parcial.rota,parcial.alternativa)) == esperadas
        end
    end

    @testset "Arestas que ativam o corte alfa e uso no solver" begin
        c = [a==b ? 0 : a==1 || b==1 ? 6 : 4 for a in 1:6, b in 1:6]
        c[4,6] = c[6,4] = 5
        c[5,6] = c[6,5] = 6
        ds = [dep,Demanda([1,10],[4//5,1//5]),fill(Demanda([2],[1]),3)...,Demanda([1,15],[3//5,2//5])]
        j = Instancia("alpha_integrado",c,ds,16,6)
        p = Politica(9//20,11//20)
        arestas = [(a,b) for a in 1:6 for b in a+1:6]
        indice = Dict(e=>k for (k,e) in enumerate(arestas))
        rota = [1,2,3,4,5,6,1]
        alternativas = enumerar_rotas(j,p).resultados
        bloco = IntegerLShaped.bloco_alpha_inteiro(rota,indice,3)
        compativeis = [IntegerLShaped.ciclo_indices(e.rota,indice) for e in alternativas
             if issubset(bloco.fixas,IntegerLShaped.ciclo_indices(e.rota,indice))]
        @test length(compativeis)==6
        valores = zeros(length(arestas))
        for a in compativeis
            valores[a] .+= 1/length(compativeis)
        end
        fracionario = IntegerLShaped.bloco_alpha_fracionario(6,arestas,indice,valores,3)
        @test fracionario.fixas==bloco.fixas && fracionario.abertos==[3,4,5]
        @test IntegerLShaped.piso_alpha(j,p,fracionario.prefixo,fracionario.abertos,fracionario.sufixo).piso == 114//25
        r = resolver_integer_l_shaped(j,p;optimizer,limitantes_parciais=false,tamanho_bloco_alpha=3)
        @test r.encerramento==:otimo && r.melhor.total==r.limite_inferior==first(alternativas).total
        @test r.cortes_alpha>0 && r.estados_alpha>0 && r.cortes_parciais==0
    end
end
