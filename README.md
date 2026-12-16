# eks-tomcat-homologacao

Ambiente de **homologação na AWS** para uma API Java que roda no **Tomcat**, em **EKS**, com banco **PostgreSQL (RDS)**. O repositório traz o desenho da arquitetura, a infraestrutura como código (Terraform), os manifestos Kubernetes e as instruções para aplicar.

> Projeto feito para o desafio técnico da TecSinapse. Nada foi aplicado em uma conta AWS real: o código foi validado com `terraform validate` e `kubeconform`.

---

## Arquitetura

```mermaid
flowchart TB
    U[Usuário] -->|HTTP 80/443| ALB

    subgraph VPC["VPC 10.0.0.0/16 · us-east-1 · 2 AZs"]
        subgraph PUB["Subnets públicas"]
            ALB[ALB<br/>criado pelo Ingress]
            NAT[NAT Gateway<br/>único]
        end
        subgraph PRIV["Subnets privadas"]
            subgraph EKS["EKS 1.36 · namespace homolog"]
                P1[Pod Tomcat]
                P2[Pod Tomcat]
            end
        end
        subgraph DB["Subnets de banco"]
            RDS[(RDS Postgres 16)]
        end
    end

    SM[Secrets Manager<br/>senha do banco]

    ALB -->|só para os nós| P1
    ALB -->|só para os nós| P2
    P1 -->|5432| RDS
    P2 -->|5432| RDS
    P1 -.->|saída para internet| NAT
    RDS -.- SM
```

### Quem fala com quem

Usuário → ALB (subnet pública) → Pods Tomcat (subnet privada) → RDS Postgres (subnet de banco).

Cada camada só conversa com a próxima, numa defesa em camadas, e quem controla isso são os Security Groups:

- o ALB aceita 80/443 da internet;
- os nós do EKS aceitam tráfego só do ALB;
- o RDS aceita a porta 5432 só dos nós do EKS.

O usuário nunca acessa o banco diretamente: quem consulta o banco é a aplicação, com as credenciais do Secret. O banco não tem IP público.

---

## Decisões

**Região: us-east-1.** Escolhi a us-east-1 por ser a região mais barata e a mais completa em serviços. Ela fica longe do Brasil, mas como é homologação, não afeta o cliente final, só o time de testes. Em produção, vale pensar na sa-east-1 (São Paulo): mesmo sendo mais cara, os dados ficam guardados dentro do país, o que ajuda com a LGPD.

**NAT Gateway: um só.** Usei apenas um NAT Gateway para economizar, já que é homologação e uma falha não afeta clientes em produção. O risco: o NAT fica em uma única AZ. Se essa AZ cair, as subnets privadas das duas AZs perdem a saída para a internet (por exemplo, para baixar imagens de container). A entrada pelo ALB continua funcionando, porque ele está nas duas AZs. Em produção, eu usaria um NAT por AZ.

**Kubernetes 1.36.** A 1.33 já está fora de suporte no EKS. A 1.37 é a mais recente, mas preferi a 1.36, a penúltima, por ser mais estável e ter mais documentação e relatos da comunidade quando preciso buscar uma correção. Ela tem suporte padrão até agosto de 2027, o que cobre a vida deste ambiente.

**Senha do banco.** A senha não é escrita por ninguém: com `manage_master_user_password = true`, o RDS gera a senha e guarda no AWS Secrets Manager. O Terraform só expõe a referência (o ARN, no output `rds_secret_arn`). No Kubernetes, o repositório tem apenas o `secret.example.yaml`, com um valor falso. A cópia com a senha real fica fora do Git, pelo `.gitignore`. Assim, mesmo com o repositório público, não há risco de vazar a senha.

**O que ficou mais simples por ser homologação:**

- Um NAT Gateway só.
- Região us-east-1, mais barata, mesmo longe do Brasil.
- Nós `t3.medium`: menos poder de processamento, mas suficiente para o ambiente. São 2 nós, com escala até 4.
- RDS em uma AZ só (`multi_az = false`), na menor máquina (`db.t4g.micro`, 20 GB).
- Banco fácil de destruir (`deletion_protection = false` e `skip_final_snapshot = true`), para recriar o ambiente rápido.

Em produção, eu mudaria: NAT por AZ, RDS Multi-AZ, máquinas maiores, proteção contra exclusão ativada e snapshot final obrigatório.

---

## Estrutura do repositório

```
.github/workflows/
  validate.yml    # CI: fmt, validate e kubeconform a cada push
terraform/
  versions.tf     # versões do Terraform e do provider AWS
  vpc.tf          # VPC, subnets públicas/privadas/banco, NAT (módulo oficial)
  eks.tf          # cluster EKS 1.36 + node group (módulo oficial)
  rds.tf          # Security Group do banco + RDS Postgres 16
  outputs.tf      # nome do cluster, comando do kubeconfig, endpoint e ARN do segredo
k8s/
  namespace.yaml
  configmap.yaml          # DB_HOST, DB_PORT, DB_NAME
  secret.example.yaml     # formato do Secret, com valor falso
  deployment.yaml         # 2 réplicas do Tomcat, probes e recursos
  service.yaml            # ClusterIP, porta 80 → 8080
  ingress.yaml            # ALB via AWS Load Balancer Controller
```

---

## Como aplicar

### Pré-requisitos

- Terraform >= 1.5.7
- AWS CLI configurada com uma conta que pode criar VPC, EKS e RDS
- kubectl e Helm
- Docker (só para a validação com kubeconform)

### 1. Criar a infraestrutura

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

### 2. Conectar o kubectl ao cluster

```bash
terraform output -raw kubeconfig_command   # mostra o comando
aws eks update-kubeconfig --region us-east-1 --name <cluster_name>
kubectl get nodes
```

### 3. Instalar o AWS Load Balancer Controller (passo manual)

O Ingress só vira um ALB se esse controller estiver instalado no cluster. Ele não está no Terraform deste projeto. Siga a documentação oficial (Helm + permissão IAM):
https://docs.aws.amazon.com/eks/latest/userguide/aws-load-balancer-controller.html

### 4. Preencher o ConfigMap

```bash
terraform output -raw rds_endpoint
```

Copie o valor e troque `TROCAR_PELO_OUTPUT_rds_endpoint` em `k8s/configmap.yaml`.

### 5. Criar o Secret com a senha real

```bash
aws secretsmanager get-secret-value \
  --secret-id "$(terraform output -raw rds_secret_arn)" \
  --query SecretString --output text
```

O retorno é um JSON com `username` e `password`. Depois:

```bash
cd ..
cp k8s/secret.example.yaml k8s/secret.yaml
# edite k8s/secret.yaml e troque o DB_PASSWORD pela senha real
```

O `k8s/secret.yaml` está no `.gitignore` e **não deve ser commitado**.

### 6. Aplicar os manifestos (nesta ordem)

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/configmap.yaml -f k8s/secret.yaml
kubectl apply -f k8s/deployment.yaml -f k8s/service.yaml -f k8s/ingress.yaml
```

Não use `kubectl apply -f k8s/` na pasta inteira, porque isso aplicaria também o `secret.example.yaml`, com a senha falsa.

### 7. Conferir

```bash
kubectl get pods -n homolog
kubectl get ingress -n homolog   # a coluna ADDRESS mostra o endereço do ALB
```

### Destruir o ambiente

Apague o Ingress **antes** do Terraform. Assim o controller remove o ALB, que senão ficaria preso na VPC e travaria o `destroy`.

```bash
kubectl delete -f k8s/ingress.yaml
cd terraform
terraform destroy
```

---

## Validação

```bash
# Terraform
cd terraform
terraform fmt -check
terraform validate

# Manifestos Kubernetes (sem precisar de cluster)
cd ..
docker run --rm -v "$(pwd)/k8s:/k8s" ghcr.io/yannh/kubeconform:latest -summary /k8s
```

Resultado: `terraform validate` → `Success!` e kubeconform → `Valid: 6, Invalid: 0, Errors: 0`.

---

## Pipeline (CI)

A cada push, o GitHub Actions (`.github/workflows/validate.yml`) roda `terraform fmt -check`, `terraform validate` e o kubeconform nos manifestos. Não usa credenciais AWS: só valida o código.

---

## Como a API real entraria

O `deployment.yaml` usa a imagem oficial `tomcat:10.1-jdk17`, que segura o lugar da API. Para a API de verdade:

1. O time gera o **WAR** da API.
2. Um **Dockerfile** `FROM tomcat:10.1-jdk17` copia o WAR para `webapps/`.
3. A imagem é publicada no **ECR**.
4. Troca-se o `image:` no `deployment.yaml` pela imagem do ECR.
5. As probes passam de `tcpSocket` para `httpGet` no endpoint de saúde da API.

As variáveis `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` e `DB_PASSWORD` precisam bater com os nomes que a aplicação espera ler.

---

## O que ficou de fora (por prioridade)

1. **AWS Load Balancer Controller:** é ele que cria o ALB a partir do Ingress. Sem ele, a aplicação não fica acessível. Hoje é um passo manual.
2. **Monitoramento:** Prometheus, Grafana e alertas, via `kube-prometheus-stack`.
3. **Health check real:** trocar a probe TCP por `httpGet` num endpoint de saúde da API.

**Também:** imagem da API real no ECR, state remoto do Terraform no S3, autoscaler para os nós e teste em cluster real.

---

## Uso de IA

Usei a IA como professora e revisora: antes de cada parte, ela explicava o conceito com analogias e me passava um molde. Eu escrevia o código, rodava `fmt`/`validate` e mandava o resultado para revisão.

- **Escritos por mim com moldes e revisão:** `versions.tf`, `vpc.tf`, `eks.tf`, `rds.tf`, `namespace.yaml`, `configmap.yaml`.
- **Vieram prontos da IA (revisei e estudei):** `outputs.tf`, `secret.example.yaml`, `deployment.yaml`, `service.yaml`, `ingress.yaml`, `validate.yml`, o diagrama Mermaid e a redação deste README, montada a partir das minhas respostas.
- **Checagem na documentação oficial:** algumas informações não batiam. Exemplos: o módulo EKS v21 mudou nomes de campos, e a versão 1.33 do Kubernetes já estava fora de suporte. Conferi na documentação da AWS e do Terraform antes de decidir.
- **Erros que a revisão pegou:** sintaxe de HCL e YAML, tags diferentes entre arquivos e o Security Group errado no RDS.
- **Minhas decisões:** região, NAT único, versão 1.36, economia em homologação e prioridade do que ficou de fora.
