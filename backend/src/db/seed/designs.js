'use strict';

// The design catalogue (demo data). The last column holds the other words a
// search can find a design by. A design's picture is the file named after its
// ID in db/seed/pictures/designs.

const DESIGNS = [
  ['D001', 'Heavy Bridal Lehenga', 'Bridal', 4500, 8000, 'lehenga choli red'],
  ['D002', 'Embroidered Bridal Set', 'Bridal', 5000, 9000, 'lehenga dupatta magenta pink'],
  ['D003', 'Silk Wedding Gown', 'Bridal', 6000, 12000, 'gown maxi ivory white'],
  ['D004', 'Golden Nikkah Dress', 'Bridal', 3500, 6000, 'golden gold'],
  ['D005', 'Formal Shalwar Kameez', 'Formal', 1800, 3200, 'navy blue women'],
  ['D006', 'Linen Executive Suit', 'Formal', 2200, 4000, 'men grey office'],
  ['D007', 'Classic Kurta Pajama', 'Formal', 1500, 2800, 'men beige'],
  ['D008', 'Sherwani Set', 'Formal', 4000, 8000, 'men groom maroon'],
  ['D009', 'Long Anarkali Frock', 'Eastern', 2500, 4500, 'royal blue'],
  ['D010', 'Printed Georgette Suit', 'Eastern', 1800, 3000, 'coral women'],
  ['D011', 'Floor-length Maxi', 'Eastern', 2000, 3800, 'frock gown emerald green'],
  ['D012', 'Cotton Palazzo Set', 'Eastern', 1500, 2500, 'kurta beige'],
  ['D013', 'Lawn Summer Suit', 'Casual', 1200, 2000, 'shalwar kameez floral pink'],
  ['D014', 'Casual Cotton Kameez', 'Casual', 900, 1500, 'shalwar mustard yellow'],
  ['D015', 'Kids Party Frock', 'Casual', 800, 1400, 'children girls pink'],
  ['D016', 'Comfy Loungewear Set', 'Casual', 1100, 1800, 'grey night'],
  ['D017', 'Party Wear Short Dress', 'Western', 2000, 4000, 'black'],
  ['D018', 'Formal Blazer & Trousers', 'Western', 3500, 6000, 'office navy women'],
  ['D019', 'Flared Midi Dress', 'Western', 2200, 3800, 'rust'],
  ['D020', 'Denim Jacket Set', 'Western', 1800, 3000, 'jeans blue'],
  ['D021', 'Embroidered Suit', 'General', 2000, 4000, 'shalwar kameez maroon'],
  ['D022', 'Printed Lawn Pair', 'General', 1200, 2200, 'shalwar kameez teal orange'],
  ['D023', 'Festive Sharara', 'General', 3000, 5500, 'orange pink eid'],
  ['D024', 'Classic Kameez', 'General', 1000, 1800, 'shalwar sage green'],
  ['D025', 'Black Embroidered Shalwar Kameez', 'Formal', 2500, 4500, 'gold women'],
  ['D026', 'White Chikankari Shalwar Kameez', 'Eastern', 2200, 3800, 'women'],
  ['D027', 'Velvet Winter Shalwar Kameez', 'Formal', 3000, 5500, 'plum purple shawl women'],
  ['D028', 'Chiffon Layered Frock', 'Eastern', 2800, 4800, 'lilac purple'],
  ['D029', 'Short Embroidered Frock', 'Eastern', 2000, 3500, 'turquoise'],
  ['D030', 'Red Velvet Anarkali Frock', 'Eastern', 3500, 6500, 'long maroon'],
  ['D031', 'Printed Lawn Frock', 'Casual', 1300, 2200, 'yellow floral'],
  ['D032', 'Kids Cotton Frock', 'Casual', 700, 1200, 'children girls mint green'],
  ['D033', 'Angrakha Style Frock', 'Eastern', 2400, 4200, 'ivory rust'],
  ['D034', 'Mehndi Yellow Gharara', 'Bridal', 3500, 6500, 'green'],
  ['D035', 'Walima Pastel Maxi', 'Bridal', 5000, 9500, 'blue gown frock'],
  ['D036', 'Red Bridal Gharara', 'Bridal', 5500, 11000, 'wedding'],
  ['D037', 'Peach Nikkah Frock', 'Bridal', 3800, 7000, 'dupatta'],
  ['D038', 'White Shalwar Kameez for Men', 'Formal', 1600, 3000, 'gents'],
  ['D039', 'Black Kurta for Men', 'Formal', 1500, 2800, 'gents trousers'],
  ['D040', 'Waistcoat Shalwar Kameez', 'Formal', 3000, 5500, 'men gents charcoal'],
  ['D041', 'Sky Blue Shalwar Kameez for Men', 'Casual', 1500, 2600, 'gents'],
  ['D042', 'Ivory Groom Sherwani', 'Bridal', 9000, 18000, 'men wedding'],
  ['D043', 'Boys Kurta Pajama', 'Casual', 900, 1600, 'kids children navy'],
  ['D044', 'Short Kurti with Trousers', 'Casual', 1200, 2200, 'embroidered women'],
  ['D045', 'Silk Sharara Kurti', 'Eastern', 2800, 5000, 'olive gold'],
];

module.exports = DESIGNS.map(([id, name, category, price_min, price_max, tags]) => ({
  id, name, category, price_min, price_max, tags, image_url: null,
}));
