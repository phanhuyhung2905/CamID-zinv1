import Foundation

enum LearningContentData {
    static let allLessons: [LearningLesson] = [
        LearningLesson(
            id: 1,
            numberLabel: "Bài 01",
            title: "Tổng quan nhiếp ảnh",
            subtitle: "Ánh sáng, khoảnh khắc và ngôn ngữ kể chuyện qua khung hình",
            durationMinutes: 5,
            level: "Cơ bản",
            diagramStyle: .overview,
            explanation: "Nhiếp ảnh thực chất là nghệ thuật viết bằng ánh sáng. Một bức ảnh giàu sức hút không phụ thuộc hoàn toàn vào thiết bị đắt tiền, mà đến từ sự kết hợp hài hòa giữa ánh sáng, bố cục, cảm xúc chủ thể và sắc màu hậu kỳ có chủ đích.",
            realExample: "Cùng một góc quán cà phê buổi sáng, nếu đặt chủ thể lệch về cạnh cửa sổ theo hướng sáng xiên 45 độ, khuôn mặt và tách cà phê sẽ hiện khối rõ ràng hơn hẳn so với đứng ngược sáng giữa phòng.",
            tips: [
                "Luôn quan sát nguồn sáng chính trước khi đưa máy lên chụp.",
                "Giữ hậu cảnh gọn gàng để người xem tập trung vào chủ thể.",
                "Chụp nhiều góc độ khác nhau: ngang tầm mắt, góc thấp và góc cao."
            ],
            practiceExercise: "Mở tab Máy ảnh, chọn một đồ vật quen thuộc gần cửa sổ và chụp 3 tấm từ 3 hướng sáng khác nhau (thuận sáng, sáng xiên, ngược sáng) rồi so sánh độ nổi khối."
        ),
        LearningLesson(
            id: 2,
            numberLabel: "Bài 02",
            title: "Khẩu độ",
            subtitle: "Kiểm soát lượng sáng và độ sâu trường ảnh (xóa phông)",
            durationMinutes: 6,
            level: "Cơ bản",
            diagramStyle: .aperture,
            explanation: "Khẩu độ (ký hiệu f/1.8, f/2.8, f/8...) là độ mở của lá khẩu trong ống kính. Số f càng nhỏ nghĩa là khẩu càng mở lớn: ánh sáng vào nhiều hơn và vùng nét mỏng hơn giúp xóa phông mạnh. Số f càng lớn thì khung hình nét sâu từ tiền cảnh đến hậu cảnh.",
            realExample: "Chụp chân dung gần thường dùng khẩu mở lớn (f/1.8 – f/2.8) để chủ thể tách khỏi phông nền. Chụp kiến trúc hay phong cảnh núi non cần nét đều nên ưu tiên khẩu nhỏ (f/8 – f/11).",
            tips: [
                "Trên iPhone, ống kính chính có khẩu độ vật lý cố định lớn, bạn có thể kết hợp Làm mờ hậu cảnh trong Phòng chỉnh màu nâng cao để kiểm soát độ sâu.",
                "Đứng gần chủ thể hơn và để hậu cảnh xa hơn sẽ tăng độ xóa phông quang học tự nhiên."
            ],
            practiceExercise: "Chụp một bông hoa hoặc tách trà ở khoảng cách gần, sau đó vào Chỉnh ảnh → Nâng cao → Hiệu ứng để thử thanh Làm mờ hậu cảnh từ 20% đến 60%."
        ),
        LearningLesson(
            id: 3,
            numberLabel: "Bài 03",
            title: "ISO",
            subtitle: "Độ nhạy sáng cảm biến và kiểm soát nhiễu hạt",
            durationMinutes: 5,
            level: "Cơ bản",
            diagramStyle: .iso,
            explanation: "ISO thể hiện mức khuếch đại tín hiệu ánh sáng của cảm biến. ISO thấp (50–200) cho ảnh sạch mịn, dải tương phản rộng nhất. Khi thiếu sáng, tăng ISO giúp ảnh sáng hơn nhưng đồng thời làm xuất hiện nhiễu hạt (noise) và giảm độ bão hòa màu.",
            realExample: "Ban ngày ngoài trời nắng, giữ ISO ở mức tối thiểu (50–100) để ảnh trong trẻo tối đa. Khi chụp phố đêm cầm tay, tăng ISO lên 800–1600 để tránh nhòe do rung tay.",
            tips: [
                "Luôn ưu tiên giữ ISO thấp nhất có thể trước khi tăng lên cao.",
                "Khi chụp đêm với ISO cao, bộ màu Đen trắng (Silver Film) hoặc Urban Night giúp hạt nhiễu trở nên nghệ thuật hơn."
            ],
            practiceExercise: "Mở Máy ảnh → Chuyên sâu → Phơi sáng, kéo ISO từ mức thấp nhất lên mức cao trong phòng kín và quan sát sự thay đổi độ nhiễu hạt."
        ),
        LearningLesson(
            id: 4,
            numberLabel: "Bài 04",
            title: "Tốc độ màn trập",
            subtitle: "Đóng băng chuyển động hay tạo vệt mờ nghệ thuật",
            durationMinutes: 6,
            level: "Cơ bản",
            diagramStyle: .shutter,
            explanation: "Tốc độ màn trập quyết định thời gian cảm biến tiếp nhận ánh sáng (1/2000s, 1/125s, 1/10s...). Tốc độ nhanh (≥ 1/500s) đóng băng giọt nước, người chạy hay chim bay. Tốc độ chậm (≤ 1/15s) tạo hiệu ứng vệt sáng xe cộ và dòng nước mượt như lụa.",
            realExample: "Chụp người đi bộ trên phố rõ nét nên dùng 1/250s trở lên. Chụp thác nước mềm mại cần tốc độ chậm 1/4s kèm chân máy cố định.",
            tips: [
                "Khi cầm tay không chân máy, hạn chế giảm tốc độ thấp hơn 1/30s để tránh nhòe hình.",
                "Kết hợp hẹn giờ 3 giây khi chụp tốc chậm để loại bỏ rung động do ngón tay bấm nút."
            ],
            practiceExercise: "Vào Máy ảnh → Chuyên sâu → Phơi sáng, thử chụp dòng nước chảy hoặc bàn tay vẫy ở 1/1000s và 1/15s để thấy rõ sự khác biệt."
        ),
        LearningLesson(
            id: 5,
            numberLabel: "Bài 05",
            title: "Tam giác phơi sáng",
            subtitle: "Cân bằng bộ ba Khẩu độ – Tốc độ – ISO",
            durationMinutes: 7,
            level: "Trung cấp",
            diagramStyle: .exposureTriangle,
            explanation: "Ba yếu tố Khẩu độ, Tốc độ màn trập và ISO liên kết chặt chẽ với nhau. Khi bạn thay đổi một thông số (ví dụ tăng tốc màn trập để bắt chuyển động), ảnh sẽ tối đi và bạn cần bù lại bằng cách tăng ISO hoặc thêm sáng để giữ đúng phơi sáng.",
            realExample: "Trong quán cà phê ánh đèn vàng, nếu giữ tốc độ 1/125s để ảnh sắc nét mà ảnh bị tối, hãy tăng ISO dần từ 200 lên 640 thay vì hạ tốc quá chậm gây nhòe.",
            tips: [
                "Dùng thanh Bù sáng EV (-0.3 đến -0.7 EV) khi chụp ngoài nắng gắt để bảo vệ chi tiết mây trời không bị cháy trắng.",
                "Quan sát biểu đồ Histogram trong mục Phân tích ảnh để kiểm tra ảnh có bị mất chi tiết sáng hoặc tối không."
            ],
            practiceExercise: "Chụp một cảnh ngược sáng ở EV 0.0 và EV -0.7, sau đó mở Phân tích ảnh để so sánh biểu đồ Histogram của hai tấm."
        ),
        LearningLesson(
            id: 6,
            numberLabel: "Bài 06",
            title: "Bố cục 1/3",
            subtitle: "Đặt chủ thể tại điểm mạnh tạo sự cân bằng tự nhiên",
            durationMinutes: 5,
            level: "Cơ bản",
            diagramStyle: .ruleOfThirds,
            explanation: "Chia khung hình thành 9 phần bằng nhau bởi 2 đường ngang và 2 đường dọc. Bốn giao điểm chính là các điểm thu hút ánh nhìn tự nhiên nhất. Đặt mắt nhân vật hoặc chủ thể chính vào các giao điểm này giúp khung hình sinh động và có khoảng thở hơn hẳn đặt cứng giữa khung.",
            realExample: "Khi chụp biển, đặt đường chân trời ở đường 1/3 dưới nếu bầu trời nhiều mây đẹp, hoặc đường 1/3 trên nếu sóng và bãi cát là điểm nhấn.",
            tips: [
                "Bật lưới Quy tắc 1/3 và Đường chân trời ngay trong Trợ lý bố cục ở tab Máy ảnh.",
                "Chừa khoảng trống phía trước hướng nhìn hoặc hướng di chuyển của chủ thể."
            ],
            practiceExercise: "Bật lưới Quy tắc 1/3 trong Máy ảnh và chụp 5 bức ảnh đời thường với chủ thể nằm đúng tại 1 trong 4 giao điểm mạnh."
        ),
        LearningLesson(
            id: 7,
            numberLabel: "Bài 07",
            title: "Chụp chân dung",
            subtitle: "Tôn lên thần thái, ánh mắt và làn da tự nhiên",
            durationMinutes: 6,
            level: "Trung cấp",
            diagramStyle: .portrait,
            explanation: "Điểm quan trọng nhất của ảnh chân dung là đôi mắt sắc nét (catchlight — ánh sáng phản chiếu trong mắt) và tông da hài hòa. Ống kính tiêu cự trung bình đến Tele giúp tỷ lệ khuôn mặt tự nhiên, không bị méo như góc siêu rộng.",
            realExample: "Đưa nhân vật đứng cách cửa sổ khoảng 1 mét, quay mặt nghiêng nhẹ về phía ánh sáng để tạo ánh sáng Rembrandt dịu nhẹ một bên má.",
            tips: [
                "Luôn chạm lấy nét trực tiếp vào mắt gần máy ảnh nhất.",
                "Thử bộ màu Portrait Pro, Soft Skin hoặc Natural Face ở cường độ 65% – 85% để da sáng mịn tự nhiên."
            ],
            practiceExercise: "Chụp một tấm chân dung gần nguồn sáng tự nhiên, sau đó áp dụng bộ màu Portrait Pro và kéo cường độ 75% để xem sự khác biệt."
        ),
        LearningLesson(
            id: 8,
            numberLabel: "Bài 08",
            title: "Chụp phong cảnh",
            subtitle: "Tạo chiều sâu tiền cảnh – trung cảnh – hậu cảnh",
            durationMinutes: 6,
            level: "Trung cấp",
            diagramStyle: .landscape,
            explanation: "Bức ảnh phong cảnh cuốn hút luôn có 3 lớp rõ ràng: tiền cảnh dẫn dắt mắt (tảng đá, con đường, hàng cây), trung cảnh chứa điểm nhấn chính và hậu cảnh tạo không gian rộng lớn (dãy núi, mây trời). Thời điểm vàng là 1 giờ sau bình minh và trước hoàng hôn.",
            realExample: "Dùng ống kính 0.5× hạ máy thấp gần mặt đất để hàng cỏ hoặc bậc thang ở tiền cảnh dẫn thẳng về phía dãy núi xa.",
            tips: [
                "Luôn bật Đường chân trời để đảm bảo đường biển hoặc núi không bị nghiêng.",
                "Bộ màu Mountain Air, Ocean Blue và Golden Hour được thiết kế riêng để tách lớp màu trời và cây xanh."
            ],
            practiceExercise: "Bật Đường dẫn thị giác + Đường chân trời và chụp một khung cảnh có ít nhất 2 lớp tiền cảnh và hậu cảnh rõ ràng."
        ),
        LearningLesson(
            id: 9,
            numberLabel: "Bài 09",
            title: "Chụp đường phố",
            subtitle: "Bắt trọn nhịp sống, hình khối và khoảnh khắc quyết định",
            durationMinutes: 6,
            level: "Trung cấp",
            diagramStyle: .street,
            explanation: "Nhiếp ảnh đường phố tôn vinh sự chân thực, hình học đô thị và tương tác con người trong khoảnh khắc thoáng qua. Thay vì chạy theo chủ thể, hãy tìm trước một phông nền có ánh sáng đẹp rồi chờ nhân vật bước vào đúng vị trí.",
            realExample: "Đứng dưới vệt nắng xiên chiếu qua mái hiên hoặc cầu đi bộ, khóa sáng vào vùng nắng và chờ người đi xe đạp lướt qua để tạo tương phản mạnh.",
            tips: [
                "Dùng chế độ Chụp liên tục khi chủ thể đang di chuyển nhanh.",
                "Bộ màu Street Pro, Concrete hoặc Classic Noir giúp nổi bật hình khối và cảm xúc đường phố."
            ],
            practiceExercise: "Tìm một vệt ánh sáng đẹp trên vỉa hè, khóa sáng AE/AF và chụp khoảnh khắc một người bước qua vùng sáng đó."
        ),
        LearningLesson(
            id: 10,
            numberLabel: "Bài 10",
            title: "Nhiếp ảnh ban đêm",
            subtitle: "Làm chủ ánh đèn đô thị và bầu trời tối sâu",
            durationMinutes: 7,
            level: "Nâng cao",
            diagramStyle: .night,
            explanation: "Chụp đêm không có nghĩa là cố kéo cả bức ảnh sáng trắng như ban ngày. Bí quyết của ảnh đêm cao cấp là giữ bầu trời đen sâu sạch nhiễu, kiểm soát ánh đèn không bị lóa cháy và khai thác phản chiếu trên mặt đường hoặc kính.",
            realExample: "Sau cơn mưa tối, hạ máy sát mặt vũng nước để lấy hình ảnh phản chiếu bảng hiệu neon đối xứng lung linh.",
            tips: [
                "Giảm nhẹ EV (-0.5 đến -1.0 EV) giúp đèn bảng hiệu không bị cháy trắng và bầu trời sạch nhiễu hơn.",
                "Thử Movie Night, Urban Night hoặc Neon Night để tôn sắc đèn đêm cực ấn tượng."
            ],
            practiceExercise: "Chụp một góc phố có đèn vào buổi tối, giảm EV xuống -0.7 rồi áp dụng bộ màu Urban Night hoặc Movie Night."
        ),
        LearningLesson(
            id: 11,
            numberLabel: "Bài 11",
            title: "Ánh sáng tự nhiên",
            subtitle: "Phân biệt ánh sáng mềm, ánh sáng cứng và giờ vàng",
            durationMinutes: 5,
            level: "Cơ bản",
            diagramStyle: .naturalLight,
            explanation: "Ánh sáng giữa trưa là ánh sáng cứng, tạo bóng đổ sắc và gắt dưới mắt. Ánh sáng ngày nhiều mây, trong bóng râm mở hoặc lúc sáng sớm/chiều muộn là ánh sáng mềm, chuyển sáng tối mượt mà và cực kỳ tôn da cũng như màu sắc.",
            realExample: "Nếu buộc phải chụp lúc trưa nắng, hãy đưa chủ thể vào sát mép bóng râm hiên nhà quay mặt ra ngoài để tận dụng ánh sáng phản xạ cực dịu.",
            tips: [
                "Tránh đặt chủ thể đứng dưới ánh nắng đỉnh đầu lúc 11h – 14h.",
                "Ánh sáng ngược lúc 16h30 – 17h30 tạo viền tóc rực vàng tuyệt đẹp."
            ],
            practiceExercise: "So sánh ảnh chụp cùng một chủ thể dưới nắng trực tiếp và trong bóng râm sát cửa sổ."
        ),
        LearningLesson(
            id: 12,
            numberLabel: "Bài 12",
            title: "Cân bằng trắng",
            subtitle: "Giữ màu trắng chuẩn xác hoặc tạo bầu không khí cảm xúc",
            durationMinutes: 5,
            level: "Trung cấp",
            diagramStyle: .whiteBalance,
            explanation: "Mỗi nguồn sáng có nhiệt độ màu (Kelvin) khác nhau: nến và đèn dây tóc rất ấm (~2800K), nắng ban ngày trung tính (~5500K), bóng râm và giờ xanh rất lạnh (~7500K). Cân bằng trắng chuẩn giúp màu da và vật thể tự nhiên; điều chỉnh có chủ đích giúp tạo sắc ấm hoài cổ hoặc lạnh điện ảnh.",
            realExample: "Khi chụp trong phòng đèn vàng bị ám cam quá mức, giảm thanh Nhiệt độ màu về phía lạnh nhẹ sẽ khôi phục sắc trắng tinh khôi.",
            tips: [
                "Kết hợp cả Nhiệt độ (Xanh ↔ Vàng) và Sắc độ (Lục ↔ Hồng tím) để khử ám đèn huỳnh quang.",
                "Trong Máy ảnh chuyên sâu, khóa Kelvin cố định giúp loạt ảnh cùng bối cảnh đồng nhất màu sắc."
            ],
            practiceExercise: "Mở một bức ảnh chụp trong nhà đèn vàng, vào Chỉnh ảnh → Thủ công và cân chỉnh Nhiệt độ + Sắc độ sao cho vùng trắng trở nên sạch sẽ."
        ),
        LearningLesson(
            id: 13,
            numberLabel: "Bài 13",
            title: "Chỉnh màu",
            subtitle: "Quy trình hậu kỳ không phá hủy từ ánh sáng đến sắc màu",
            durationMinutes: 7,
            level: "Nâng cao",
            diagramStyle: .colorGrading,
            explanation: "Quy trình chỉnh màu chuyên nghiệp luôn đi theo 3 bước: (1) Cân bằng phơi sáng, tương phản, vùng sáng/tối trước; (2) Áp dụng bộ màu nền và điều chỉnh cường độ hợp lý; (3) Tinh chỉnh HSL, Đường cong RGB và Chia tông để hoàn thiện cá tính riêng.",
            realExample: "Một bức ảnh chụp biển hơi nhạt màu: trước hết hạ Vùng sáng -20 để hiện mây, chọn bộ màu Ocean Blue ở 70%, rồi vào HSL tăng nhẹ bão hòa Xanh ngọc.",
            tips: [
                "Luôn dùng nút So sánh trước/sau để tránh chỉnh quá tay gây bệt màu.",
                "Lưu công thức ưng ý thành Bộ màu cá nhân để áp dụng nhất quán cho cả bộ ảnh."
            ],
            practiceExercise: "Chỉnh một tấm ảnh bằng 1 bộ màu yêu thích, tinh chỉnh thêm Đường cong RGB và HSL rồi lưu thành Bộ màu cá nhân của riêng bạn."
        ),
        LearningLesson(
            id: 14,
            numberLabel: "Bài 14",
            title: "Phong cách điện ảnh",
            subtitle: "Tạo chất phim rạp qua tương phản màu, tỷ lệ khung và hạt phim",
            durationMinutes: 7,
            level: "Nâng cao",
            diagramStyle: .cinemaStyle,
            explanation: "Chất điện ảnh (Cinematic) đến từ sự tiết chế bảng màu (thường chỉ 2 tông đối lập như Xanh cổ vịt – Cam hoặc Xanh thẫm – Vàng ấm), dải sáng được kiểm soát mềm mại, tỷ lệ khung hình rộng 16:9 và lớp hạt phim hữu cơ tinh tế.",
            realExample: "Cắt ảnh sang tỷ lệ 16:9, áp dụng bộ màu Cinema Pro hoặc Teal Orange ở cường độ 80%, thêm 15% Hạt phim và 20% Tối góc sẽ lập tức biến ảnh đời thường thành khung hình phim.",
            tips: [
                "Chú ý ánh sáng tương phản rõ giữa chủ thể sáng và hậu cảnh tối hơn.",
                "Dùng Chia tông (Split Toning) trong Phòng chỉnh màu nâng cao: vàng ấm vùng sáng + xanh lam/ngọc vùng tối."
            ],
            practiceExercise: "Chọn một bức ảnh đường phố hoặc chân dung buổi chiều, cắt tỷ lệ 16:9 và áp dụng một bộ màu trong danh mục Điện ảnh."
        )
    ]
}
