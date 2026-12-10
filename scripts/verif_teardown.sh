#!/usr/bin/env bash
# Usage : B=b11 bash scripts/verif_teardown.sh   (aucune modification, que des lectures)
# Contrôle du teardown, lecture seule : API de tags, rôles IAM, puis chaque service, puis l'état
# réel de chaque ARN encore indexé. Sortie en texte, à recopier dans docs/teardown.md.
set -uo pipefail
: "${B:=b11}"
export AWS_PROFILE="${AWS_PROFILE:-velov}" AWS_REGION="${AWS_REGION:-eu-north-1}" MSYS_NO_PATHCONV=1
echo "Contrôle du $(date -u +%FT%TZ), région $AWS_REGION"
echo; echo "## API de tags (Project=velov, Owner=$B)"
ARNS=$(aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=velov Key=Owner,Values=$B \
  --query 'ResourceTagMappingList[].ResourceARN' --output text)
echo "${ARNS:-<vide>}" | tr '\t' '\n'
echo; echo "## Rôles IAM velov-*"
aws iam list-roles --query "Roles[?starts_with(RoleName, 'velov-')].RoleName" --output json
echo; echo "## Recherche directe par service"
printf 'clusters ECS actifs      : %s\n' "$(aws ecs list-clusters --query 'clusterArns' --output text)"
printf 'définitions de tâche ACTIVE : %s\n' "$(aws ecs list-task-definitions --family-prefix velov --status ACTIVE --output text)"
printf 'dépôts ECR               : %s\n' "$(aws ecr describe-repositories --query 'repositories[].repositoryName' --output text)"
printf 'buckets S3               : %s\n' "$(aws s3api list-buckets --query 'Buckets[].Name' --output text)"
printf 'secrets (même supprimés) : %s\n' "$(aws secretsmanager list-secrets --include-planned-deletion --query 'SecretList[].Name' --output text)"
printf 'journaux /velov          : %s\n' "$(aws logs describe-log-groups --log-group-name-prefix /velov --query 'logGroups[].logGroupName' --output text)"
printf 'groupes de sécurité velov : %s\n' "$(aws ec2 describe-security-groups --filters Name=group-name,Values='velov*' --query 'SecurityGroups[].GroupId' --output text)"
printf 'interfaces réseau velov  : %s\n' "$(aws ec2 describe-network-interfaces --filters Name=group-name,Values='velov*' --query 'NetworkInterfaces[].NetworkInterfaceId' --output text)"
printf 'IP élastiques            : %s\n' "$(aws ec2 describe-addresses --query 'Addresses[].PublicIp' --output text)"
printf 'budgets                  : %s\n' "$(aws budgets describe-budgets --account-id "$(aws sts get-caller-identity --query Account --output text)" --query 'Budgets[].BudgetName' --output text)"
echo; echo "## État réel de chaque ARN encore indexé"
for a in $ARNS; do
  case "$a" in
    *:cluster/*)  s=$(aws ecs describe-clusters --clusters "$a" --query 'clusters[0].status' --output text) ;;
    *:service/*)  c=$(echo "$a" | cut -d/ -f2); s=$(aws ecs describe-services --cluster "$c" --services "$a" --query 'services[0].status' --output text 2>&1 | tail -1) ;;
    *:task/*)     c=$(echo "$a" | cut -d/ -f2); s=$(aws ecs describe-tasks --cluster "$c" --tasks "$a" --query 'tasks[0].lastStatus' --output text 2>&1 | tail -1) ;;
    *:task-definition/*) s=$(aws ecs describe-task-definition --task-definition "$a" --query 'taskDefinition.status' --output text 2>&1 | tail -1) ;;
    *:security-group-rule/*)
      id=${a##*/}
      r=$(aws ec2 describe-security-group-rules --security-group-rule-ids "$id" --output text 2>&1)
      if [[ "$r" == *NotFound* ]]; then s="n'existe plus (InvalidSecurityGroupRuleId.NotFound)"; else s="EXISTE : $r"; fi ;;
    *) s="à vérifier à la main" ;;
  esac
  printf '%-90s %s\n' "$a" "$s"
done
