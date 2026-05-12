if vim.g.loaded_courier then return end
vim.g.loaded_courier = true

vim.api.nvim_create_user_command("CourierStart", function()
  require("courier").open()
end, { desc = "Open courier.nvim — in-editor API client" })

vim.api.nvim_create_user_command("CourierClose", function()
  require("courier").close()
end, { desc = "Close courier.nvim" })
