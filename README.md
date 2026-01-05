# terraform-aws-basic-web-infra
Terraform sample for a basic AWS web infrastructure

## Result (Web Page)

<img width="1470" height="956" alt="Web page accessed via Application Load Balancer" src="https://github.com/user-attachments/assets/beaba91a-85d5-42dc-a70f-f4e4c770e026" />

## Cleanup / Stopping Billing Resources

To delete billing-related resources without deleting the entire infrastructure,
comment out the following section in `main.tf`:

- 👉 https://github.com/rayjasm/terraform-aws-basic-web-infra/blob/main/terraform/main.tf#L142-L250

This section contains resources that incur AWS charges (such as EC2 and load balancers).

After commenting out this part, apply the changes.

**By commenting out this section and running `terraform apply`, Terraform will destroy
the corresponding AWS resources.**  
