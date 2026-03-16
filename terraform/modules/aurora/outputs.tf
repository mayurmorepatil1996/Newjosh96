output "primary_endpoint" { value = aws_rds_cluster.primary.endpoint }
output "primary_reader_endpoint" { value = aws_rds_cluster.primary.reader_endpoint }
output "dr_reader_endpoint" { value = aws_rds_cluster.dr.reader_endpoint }
output "global_cluster_id" { value = aws_rds_global_cluster.main.id }
